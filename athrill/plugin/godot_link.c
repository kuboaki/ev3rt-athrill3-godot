/* SPDX-License-Identifier: MIT
 * Athrill3のEV3ボード（lego,ev3-body）とGodotを、UDPでつなぐプラグイン。
 * 車輪の回転とエンコーダーはここで計算し、Godotへは車輪の速さを送る。 */
#include "ev3_motors.h"

#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <math.h>
#include <netinet/in.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/socket.h>
#include <time.h>
#include <unistd.h>

enum { STEP_HZ = 1000, SEND_EVERY = 10, OUT_SIZE = 68, IN_SIZE = 24, VERSION = 2 };
enum { CATCH_UP_USEC = 20000 }; /* 実時間からの遅れを取り戻してよい量 */
static const double DEGREE = 180 / 3.14159265358979323846;

typedef struct {
	const AthrillDeviceTargetOps *target_ops;
	void *target;
	const AthrillDeviceNode *node;
	Ev3Config config;
	Ev3Motor motors[EV3_PORTS];
	double angle[EV3_PORTS], speed[EV3_PORTS], duty[EV3_PORTS]; /* rad, rad/s, 比 */
	double lag;	/* 車輪の速さの時定数（秒、0.005以上） */
	uint64 hz, duration, deadline;
	uint32 steps, sequence;
	int64_t offset;	/* 実時刻 - 仮想時刻（マイクロ秒） */
	uint32_t front_wall;	/* 正面の壁が要るアプリなら1。run.shが決める */
	int socket;
	struct sockaddr_in godot;
	AthrillDeviceEv3Sample sample;
} Link;

/* パケットはリトルエンディアン。docs/link.mdの表と合わせる。 */
static void put32(uint8_t *p, uint32_t v)
{
	for (int i = 0; i < 4; i++) {
		p[i] = (uint8_t)(v >> (8 * i));
	}
}

static uint32_t get32(const uint8_t *p)
{
	return p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24;
}

static void put_float(uint8_t *p, double value)
{
	float f = (float)value;
	uint32_t v;
	memcpy(&v, &f, sizeof(v));
	put32(p, v);
}

static double get_float(const uint8_t *p)
{
	uint32_t v = get32(p);
	float f;
	memcpy(&f, &v, sizeof(f));
	return f;
}

static sint32 sample_at(void *instance, uint64 clock, AthrillDeviceEv3Sample *sample)
{
	(void)clock;	/* 時刻によらず、Godotから届いた最新の値を返す */
	*sample = ((Link *)instance)->sample;
	return 0;
}

static uint64 next_change(void *instance, uint64 clock)
{
	const Link *link = instance;
	return link->deadline > clock ? link->deadline : clock + link->duration;
}

static uint32 battery_mv(void *instance)
{
	return ((Link *)instance)->config.battery_mv;
}

static const AthrillDeviceEv3InputOps input_ops = {
	ATHRILL_DEVICE_ABI_MAJOR, ATHRILL_DEVICE_ABI_MINOR, sizeof(input_ops),
	sample_at, next_change, battery_mv
};

static void send_state(Link *link)
{
	uint8_t p[OUT_SIZE];
	uint64 usec = link->deadline / (link->hz / 1000000);
	memcpy(p, "E3AT", 4);
	put32(p + 4, VERSION);
	put32(p + 8, (uint32_t)usec);
	put32(p + 12, (uint32_t)(usec >> 32));
	for (int i = 0; i < EV3_PORTS; i++) {
		put_float(p + 16 + 4 * i, link->speed[i] * DEGREE);
		put_float(p + 32 + 4 * i, link->angle[i] * DEGREE);
		put_float(p + 48 + 4 * i, link->duty[i]);
	}
	put32(p + 64, link->front_wall);
	/* Godotが動いていないときの送信エラーは無視する */
	(void)!sendto(link->socket, p, sizeof(p), 0, (struct sockaddr *)&link->godot, sizeof(link->godot));
}

static void receive_sensors(Link *link)
{
	uint8_t p[IN_SIZE + 1];
	for (int i = 0; i < 100; i++) {
		ssize_t size = recv(link->socket, p, sizeof(p), 0);
		if (size < 0) {
			if (errno == ECONNREFUSED || errno == EINTR) {
				continue;
			}
			return;
		}
		if (size != IN_SIZE || memcmp(p, "E3GD", 4) || get32(p + 4) != VERSION) {
			continue;
		}
		double reflected = get_float(p + 16), distance = get_float(p + 20);
		if (!(reflected >= 0 && reflected <= 100) || !(distance >= 0)) {
			continue;
		}
		link->sample.touch[0] = get32(p + 8) != 0;
		link->sample.touch[1] = get32(p + 12) != 0;
		link->sample.reflected = reflected;
		link->sample.distance = distance;
	}
}

/* 車輪の速さを1ステップ進める。friction は、無負荷でも回し続けるのに要る電圧
 * （無負荷電流0.060 A、停動電流1.8 A、9 V。athrill-deviceと同じLEGOの資料）を
 * 速さに直したもの。惰性（coast）では、この摩擦だけで止まる。 */
static double turn_wheel(const Link *link, MotorKind kind, const Ev3Drive *drive, double speed)
{
	static const Ev3Drive full = { .duty = 1 };
	const Ev3Drive powered = { .duty = drive->duty };
	const double ratio = 1.0 / STEP_HZ / link->lag;
	const double loss = kind == LARGE ? 0.060 / 1.8 : 0.080 / 0.8;
	const double friction = ev3_motor_target(kind, 9000, &full, 0) * loss * ratio;
	speed += (ev3_motor_target(kind, link->config.battery_mv, &powered, 0) -
		(1 - drive->coast) * speed) * ratio;
	return fabs(speed) <= friction ? 0 : speed - copysign(friction, speed);
}

/* 実時間より速く進まないように待つ。Athrill3のDEBUG_FUNC_REAL_TIMEは、遅れたあとに
 * 実時間より速く進んで追いつこうとするので、走行体が急に速く動いて見える。
 * ここでは、遅れをCATCH_UP_USECまでで打ち切り、そのあとは普通の速さで進める。 */
static void keep_pace(Link *link)
{
	struct timespec t;
	clock_gettime(CLOCK_MONOTONIC, &t);
	int64_t wall = (int64_t)t.tv_sec * 1000000 + t.tv_nsec / 1000;
	int64_t offset = wall - (int64_t)(link->deadline / (link->hz / 1000000));
	if (link->steps == 0 || offset > link->offset + CATCH_UP_USEC) {
		link->offset = offset - (link->steps ? CATCH_UP_USEC : 0);
	} else if (offset < link->offset) {
		int64_t wait = link->offset - offset;
		t.tv_sec = wait / 1000000;
		t.tv_nsec = wait % 1000000 * 1000;
		nanosleep(&t, NULL);
	}
}

static sint32 step(Link *link)
{
	keep_pace(link);
	for (int i = 0; i < EV3_PORTS; i++) {
		Ev3Drive drive;
		if (ev3_motor_command(&link->motors[i], link->deadline, link->duration, FALSE, &drive) != 0) {
			return -1;
		}
		if (link->config.motors[i] != NO_MOTOR) {
			link->speed[i] = turn_wheel(link, link->config.motors[i], &drive, link->speed[i]);
			link->angle[i] += link->speed[i] / STEP_HZ;
			link->duty[i] = drive.duty;
		}
	}
	if (++link->steps % SEND_EVERY == 0) {
		send_state(link);
	}
	receive_sensors(link);
	for (int i = 0; i < EV3_PORTS; i++) {
		if (ev3_motor_schedule(&link->motors[i], link->deadline, link->duration, link->angle[i]) != 0) {
			return -1;
		}
	}
	link->deadline += link->duration;
	return 0;
}

static sint32 link_tick(void *instance, uint64 now, AthrillDeviceTickResult *result)
{
	Link *link = instance;
	for (;;) {
		uint64 next = link->deadline;
		for (int i = 0; i < EV3_PORTS; i++) {
			if (ev3_motor_emit(&link->motors[i], now) != 0) {
				return -1;
			}
			uint64 edge = ev3_motor_next(&link->motors[i]);
			if (edge < next) {
				next = edge;
			}
		}
		if (link->deadline > now) {
			result->contract = ATHRILL_DEVICE_TICK_DEADLINE;
			result->can_skip = TRUE;
			result->next_event_interval = next - now;
			return 0;
		}
		if (step(link) != 0) {
			return -1;
		}
	}
}

static sint32 link_reset(void *instance)
{
	Link *link = instance;
	uint64 now = link->target_ops->time_now(link->target);
	link->deadline = now + link->duration;
	link->steps = 0;
	for (int i = 0; i < EV3_PORTS; i++) {
		link->angle[i] = link->speed[i] = link->duty[i] = 0;
		if (ev3_motor_reset(&link->motors[i], now, 0) != 0) {
			return -1;
		}
	}
	return 0;
}

static sint32 link_connect(void *instance, const AthrillDeviceConnectArgs *args)
{
	Link *link = instance;
	const AthrillDeviceResourceOps *resources = args->resources;
	if (!resources || resources->abi_minor < 35 || resources->struct_size < sizeof(*resources) ||
	    !resources->ev3_input_provide) {
		fprintf(stderr, "godot-link: Athrill3の版が合いません（ABI 1.35が必要です）\n");
		return -1;
	}
	for (int i = 0; i < EV3_PORTS; i++) {
		if (ev3_motor_connect(&link->motors[i], args, link->node, (uint32)i) != 0) {
			return -1;
		}
	}
	return resources->ev3_input_provide(args->context, &input_ops, link);
}

static void link_destroy(void *instance)
{
	Link *link = instance;
	if (link->socket >= 0) {
		close(link->socket);
	}
	free(link);
}

static long setting(const AthrillDeviceCreateArgs *args, const char *key, long standard)
{
	const char *text = ev3_setting(args, key);
	return text ? strtol(text, NULL, 10) : standard;
}

static sint32 link_create(const AthrillDeviceCreateArgs *args, void **instance)
{
	const AthrillDeviceTargetOps *ops = args->target_ops;
	if (!ops || !ops->time_now || !ops->time_frequency_hz || !ops->host_value) {
		return -1;
	}
	Link *link = calloc(1, sizeof(*link));
	if (!link) {
		return -1;
	}
	link->target_ops = ops;
	link->target = args->target;
	link->node = args->node;
	link->hz = ops->time_frequency_hz(args->target);
	link->duration = link->hz / STEP_HZ;
	link->lag = setting(args, "DEVICE_CONFIG_GODOT_MOTOR_LAG_MS", 30) / 1000.0;
	link->front_wall = setting(args, "DEVICE_CONFIG_GODOT_FRONT_WALL", 0) != 0;
	link->sample.distance = INFINITY;
	link->godot.sin_family = AF_INET;
	link->godot.sin_port = htons((uint16_t)setting(args, "DEVICE_CONFIG_GODOT_UDP_PORT", 17001));
	link->godot.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
	link->socket = socket(AF_INET, SOCK_DGRAM, 0);
	if (link->hz < 1000000 || link->hz % 1000000 || link->socket < 0 || link->lag < 0.005 ||
	    fcntl(link->socket, F_SETFL, O_NONBLOCK) != 0 || ev3_configure(args, &link->config, FALSE) != 0) {
		fprintf(stderr, "godot-link: 準備できませんでした\n");
		link_destroy(link);
		return -1;
	}
	for (int i = 0; i < EV3_PORTS; i++) {
		link->motors[i].present = link->config.motors[i] != NO_MOTOR;
		link->motors[i].target_ops = ops;
		link->motors[i].target = args->target;
	}
	*instance = link;
	return 0;
}

static const AthrillDeviceModelOps model = {
	.abi_major = ATHRILL_DEVICE_ABI_MAJOR, .abi_minor = ATHRILL_DEVICE_ABI_MINOR,
	.struct_size = sizeof(AthrillDeviceModelOps), .model_name = "godot-link", .model_version = "1",
	.create = link_create, .destroy = link_destroy, .connect = link_connect,
	.reset = link_reset, .tick = link_tick
};

static const char *const compatibles[] = { "lego,ev3-body" };
static const AthrillDeviceModelRegistration models[] = { { compatibles, 1, &model } };

__attribute__((visibility("default"))) const AthrillDevicePlugin athrill_device_plugin_v1 = {
	ATHRILL_DEVICE_PLUGIN_MAGIC, ATHRILL_DEVICE_ABI_MAJOR, ATHRILL_DEVICE_ABI_MINOR,
	sizeof(AthrillDevicePlugin), "godot-link", "1", models, 1
};
