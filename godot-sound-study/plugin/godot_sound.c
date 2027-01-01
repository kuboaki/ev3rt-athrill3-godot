/* SPDX-License-Identifier: MIT
 * EV3のスピーカーの信号を見張り、音の高さをUDPでGodotへ送るプラグイン。
 * EV3RTは、eHRPWM0の周期で音の高さを、パルスの幅で音量を決め、
 * アンプのスイッチ（GPIO）で音を出したり止めたりする。 */
#include "athrill_device_if.h"

#include <arpa/inet.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <unistd.h>

enum { OUT_SIZE = 24, VERSION = 1, REPEATS_PER_SECOND = 20, MAX_HZ = 24000 };

typedef struct {
	const AthrillDeviceTargetOps *target_ops;
	void *target;
	const AthrillDeviceResourceOps *resources;
	void *context;
	AthrillDevicePwmChannel pwm;
	AthrillDeviceGpioLine amplifier;
	std_bool running, amplifier_on;
	uint64 hz, last, deadline;
	double frequency, duty;	/* 音が止まっているときは、どちらも0 */
	int socket;
	struct sockaddr_in godot;
} Sound;

static void put32(uint8_t *p, uint32_t v)
{
	for (int i = 0; i < 4; i++) {
		p[i] = (uint8_t)(v >> (8 * i));
	}
}

static void put_float(uint8_t *p, double value)
{
	float f = (float)value;
	uint32_t v;
	memcpy(&v, &f, sizeof(v));
	put32(p, v);
}

/* パケットはリトルエンディアン。README.mdの表と合わせる。 */
static void send_tone(Sound *sound, uint64 clock)
{
	uint8_t p[OUT_SIZE];
	if (clock < sound->last) {
		clock = sound->last;
	}
	sound->last = clock;
	uint64 usec = clock / (sound->hz / 1000000);
	memcpy(p, "E3SD", 4);
	put32(p + 4, VERSION);
	put32(p + 8, (uint32_t)usec);
	put32(p + 12, (uint32_t)(usec >> 32));
	put_float(p + 16, sound->frequency);
	put_float(p + 20, sound->duty);
	/* Godotが動いていないときの送信エラーは無視する */
	(void)!sendto(sound->socket, p, sizeof(p), 0, (struct sockaddr *)&sound->godot, sizeof(sound->godot));
}

static void update(Sound *sound, uint64 clock, const AthrillDevicePwmSample *pwm)
{
	double frequency = 0, duty = 0;
	if (sound->amplifier_on && pwm->enabled && pwm->high_clocks && pwm->high_clocks < pwm->period_clocks) {
		frequency = (double)sound->hz / (double)pwm->period_clocks;
		duty = (double)pwm->high_clocks / (double)pwm->period_clocks;
	}
	if (frequency > MAX_HZ) {
		/* WAVの再生（64 kHzのパルス）には対応していない */
		frequency = duty = 0;
	}
	if (frequency != sound->frequency || duty != sound->duty) {
		sound->frequency = frequency;
		sound->duty = duty;
		send_tone(sound, clock);
	}
}

static void pwm_changed(void *instance, uint32 channel, uint64 clock, const AthrillDevicePwmSample *pwm)
{
	(void)channel;
	if (((Sound *)instance)->running) {
		update(instance, clock, pwm);
	}
}

static void amplifier_changed(void *instance, std_bool high)
{
	Sound *sound = instance;
	AthrillDevicePwmSample pwm;
	if (sound->running && sound->pwm.ops->sample(sound->pwm.instance, sound->pwm.channel, &pwm) == 0) {
		sound->amplifier_on = high;
		update(sound, sound->target_ops->time_now(sound->target), &pwm);
	}
}

/* 変化がなくても、今の音を送り直す。Godotはこれで時刻を合わせ、Athrill3の停止にも気づく。 */
static sint32 sound_tick(void *instance, uint64 now, AthrillDeviceTickResult *result)
{
	Sound *sound = instance;
	while (sound->deadline <= now) {
		send_tone(sound, sound->deadline);
		sound->deadline += sound->hz / REPEATS_PER_SECOND;
	}
	result->contract = ATHRILL_DEVICE_TICK_DEADLINE;
	result->can_skip = TRUE;
	result->next_event_interval = sound->deadline - now;
	return 0;
}

static sint32 sound_reset(void *instance)
{
	Sound *sound = instance;
	AthrillDevicePwmSample pwm;
	std_bool high = FALSE;
	sound->running = FALSE;
	if (sound->resources->gpio_read(sound->context, sound->amplifier, &high) != 0 ||
	    sound->pwm.ops->sample(sound->pwm.instance, sound->pwm.channel, &pwm) != 0) {
		return -1;
	}
	uint64 now = sound->target_ops->time_now(sound->target);
	sound->last = now;
	sound->deadline = now + sound->hz / REPEATS_PER_SECOND;
	sound->frequency = sound->duty = 0;
	sound->amplifier_on = high;
	sound->running = TRUE;
	update(sound, now, &pwm);
	return 0;
}

static sint32 sound_connect(void *instance, const AthrillDeviceConnectArgs *args)
{
	Sound *sound = instance;
	sound->resources = args->resources;
	sound->context = args->context;
	if (sound->resources->get_pwm(args->context, "pwms", 0, &sound->pwm) != 0) {
		return -1;
	}
	const AthrillDevicePwmProviderOps *ops = sound->pwm.ops;
	if (ops->abi_minor < 35 || ops->struct_size < sizeof(*ops) || !ops->watch_changes) {
		fprintf(stderr, "godot-sound: Athrill3の版が合いません（ABI 1.35が必要です）\n");
		return -1;
	}
	if (ops->watch_changes(sound->pwm.instance, sound->pwm.channel, pwm_changed, sound) != 0 ||
	    sound->resources->get_gpio(args->context, "enable-gpios", 0, &sound->amplifier) != 0) {
		return -1;
	}
	return sound->resources->watch_gpio(args->context, sound->amplifier, amplifier_changed, sound);
}

static void sound_destroy(void *instance)
{
	Sound *sound = instance;
	if (sound->socket >= 0) {
		close(sound->socket);
	}
	free(sound);
}

static sint32 sound_create(const AthrillDeviceCreateArgs *args, void **instance)
{
	const AthrillDeviceTargetOps *ops = args->target_ops;
	const char *port = NULL;
	if (!ops || !ops->time_now || !ops->time_frequency_hz || !ops->host_value) {
		return -1;
	}
	Sound *sound = calloc(1, sizeof(*sound));
	if (!sound) {
		return -1;
	}
	if (ops->host_value(args->target, "DEVICE_CONFIG_GODOT_SOUND_UDP_PORT", &port) != 0) {
		port = NULL;
	}
	sound->target_ops = ops;
	sound->target = args->target;
	sound->hz = ops->time_frequency_hz(args->target);
	sound->godot.sin_family = AF_INET;
	sound->godot.sin_port = htons((uint16_t)(port ? strtol(port, NULL, 10) : 17002));
	sound->godot.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
	sound->socket = socket(AF_INET, SOCK_DGRAM, 0);
	if (sound->hz < 1000000 || sound->hz % 1000000 || sound->socket < 0 ||
	    fcntl(sound->socket, F_SETFL, O_NONBLOCK) != 0) {
		fprintf(stderr, "godot-sound: 準備できませんでした\n");
		sound_destroy(sound);
		return -1;
	}
	*instance = sound;
	return 0;
}

static const AthrillDeviceModelOps model = {
	.abi_major = ATHRILL_DEVICE_ABI_MAJOR, .abi_minor = ATHRILL_DEVICE_ABI_MINOR,
	.struct_size = sizeof(AthrillDeviceModelOps), .model_name = "godot-sound", .model_version = "1",
	.create = sound_create, .destroy = sound_destroy, .connect = sound_connect,
	.reset = sound_reset, .tick = sound_tick
};

static const char *const compatibles[] = { "godot-horn" };
static const AthrillDeviceModelRegistration models[] = { { compatibles, 1, &model } };

__attribute__((visibility("default"))) const AthrillDevicePlugin athrill_device_plugin_v1 = {
	ATHRILL_DEVICE_PLUGIN_MAGIC, ATHRILL_DEVICE_ABI_MAJOR, ATHRILL_DEVICE_ABI_MINOR,
	sizeof(AthrillDevicePlugin), "godot-sound", "1", models, 1
};
