#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <pthread.h>

enum { OP_POINTER = 1, OP_PUMP = 2 };

typedef struct {
    int32_t kind;
    int32_t phase;
    double x;
    double y;
    int64_t timestamp_us;
    int64_t dt_us;
} Op;

typedef struct {
    int alive;
    uint32_t width;
    uint32_t height;
    Op *ops;
    uint64_t op_count;
    uint64_t op_cap;
    int frame_ready;
    uint64_t hash;
    uint8_t *rgba;
    uint64_t rgba_len;
    uint8_t *json;
    uint64_t json_len;
} Slot;

static pthread_mutex_t g_mu = PTHREAD_MUTEX_INITIALIZER;
static Slot *g_slots = NULL;
static int32_t g_count = 0;
static int32_t g_cap = 0;

static Slot *slot_of(int32_t handle) {
    if (handle <= 0 || handle > g_count) {
        return NULL;
    }
    Slot *s = &g_slots[handle - 1];
    if (!s->alive) {
        return NULL;
    }
    return s;
}

static int grow_ops(Slot *s) {
    if (s->op_count < s->op_cap) {
        return 1;
    }
    uint64_t next = s->op_cap == 0 ? 8 : s->op_cap * 2;
    Op *ops = (Op *)realloc(s->ops, (size_t)next * sizeof(Op));
    if (!ops) {
        return 0;
    }
    s->ops = ops;
    s->op_cap = next;
    return 1;
}

static int32_t copy_out(const uint8_t *src, uint64_t len, uint8_t *out, uint64_t out_len) {
    if (len > 2147483647ull) {
        return -3;
    }
    if (out && out_len >= len && len > 0) {
        memcpy(out, src, (size_t)len);
    }
    return (int32_t)len;
}

int32_t pulse_embedder_store_create(uint32_t width, uint32_t height) {
    if (width == 0 || height == 0) {
        return -2;
    }
    pthread_mutex_lock(&g_mu);
    if (g_count == g_cap) {
        int32_t next = g_cap == 0 ? 4 : g_cap * 2;
        Slot *slots = (Slot *)realloc(g_slots, (size_t)next * sizeof(Slot));
        if (!slots) {
            pthread_mutex_unlock(&g_mu);
            return -3;
        }
        g_slots = slots;
        g_cap = next;
    }
    Slot *s = &g_slots[g_count];
    memset(s, 0, sizeof(*s));
    s->alive = 1;
    s->width = width;
    s->height = height;
    g_count += 1;
    int32_t handle = g_count;
    pthread_mutex_unlock(&g_mu);
    return handle;
}

int32_t pulse_embedder_store_alive(int32_t handle) {
    pthread_mutex_lock(&g_mu);
    int32_t ok = slot_of(handle) ? 1 : 0;
    pthread_mutex_unlock(&g_mu);
    return ok;
}

uint32_t pulse_embedder_store_width(int32_t handle) {
    pthread_mutex_lock(&g_mu);
    Slot *s = slot_of(handle);
    uint32_t w = s ? s->width : 0;
    pthread_mutex_unlock(&g_mu);
    return w;
}

uint32_t pulse_embedder_store_height(int32_t handle) {
    pthread_mutex_lock(&g_mu);
    Slot *s = slot_of(handle);
    uint32_t h = s ? s->height : 0;
    pthread_mutex_unlock(&g_mu);
    return h;
}

int32_t pulse_embedder_store_append_pointer(int32_t handle, int32_t phase, double x, double y, int64_t timestamp_us) {
    pthread_mutex_lock(&g_mu);
    Slot *s = slot_of(handle);
    if (!s || !grow_ops(s)) {
        pthread_mutex_unlock(&g_mu);
        return s ? -3 : -1;
    }
    Op *op = &s->ops[s->op_count++];
    memset(op, 0, sizeof(*op));
    op->kind = OP_POINTER;
    op->phase = phase;
    op->x = x;
    op->y = y;
    op->timestamp_us = timestamp_us;
    pthread_mutex_unlock(&g_mu);
    return 0;
}

int32_t pulse_embedder_store_append_pump(int32_t handle, int64_t dt_us) {
    pthread_mutex_lock(&g_mu);
    Slot *s = slot_of(handle);
    if (!s || !grow_ops(s)) {
        pthread_mutex_unlock(&g_mu);
        return s ? -3 : -1;
    }
    Op *op = &s->ops[s->op_count++];
    memset(op, 0, sizeof(*op));
    op->kind = OP_PUMP;
    op->dt_us = dt_us;
    pthread_mutex_unlock(&g_mu);
    return 0;
}

uint64_t pulse_embedder_store_op_count(int32_t handle) {
    pthread_mutex_lock(&g_mu);
    Slot *s = slot_of(handle);
    uint64_t n = s ? s->op_count : 0;
    pthread_mutex_unlock(&g_mu);
    return n;
}

int32_t pulse_embedder_store_op_kind(int32_t handle, uint64_t index) {
    pthread_mutex_lock(&g_mu);
    Slot *s = slot_of(handle);
    int32_t kind = (s && index < s->op_count) ? s->ops[index].kind : 0;
    pthread_mutex_unlock(&g_mu);
    return kind;
}

int32_t pulse_embedder_store_op_phase(int32_t handle, uint64_t index) {
    pthread_mutex_lock(&g_mu);
    Slot *s = slot_of(handle);
    int32_t phase = (s && index < s->op_count) ? s->ops[index].phase : 0;
    pthread_mutex_unlock(&g_mu);
    return phase;
}

double pulse_embedder_store_op_x(int32_t handle, uint64_t index) {
    pthread_mutex_lock(&g_mu);
    Slot *s = slot_of(handle);
    double x = (s && index < s->op_count) ? s->ops[index].x : 0.0;
    pthread_mutex_unlock(&g_mu);
    return x;
}

double pulse_embedder_store_op_y(int32_t handle, uint64_t index) {
    pthread_mutex_lock(&g_mu);
    Slot *s = slot_of(handle);
    double y = (s && index < s->op_count) ? s->ops[index].y : 0.0;
    pthread_mutex_unlock(&g_mu);
    return y;
}

int64_t pulse_embedder_store_op_ts(int32_t handle, uint64_t index) {
    pthread_mutex_lock(&g_mu);
    Slot *s = slot_of(handle);
    int64_t ts = (s && index < s->op_count) ? s->ops[index].timestamp_us : 0;
    pthread_mutex_unlock(&g_mu);
    return ts;
}

int64_t pulse_embedder_store_op_dt(int32_t handle, uint64_t index) {
    pthread_mutex_lock(&g_mu);
    Slot *s = slot_of(handle);
    int64_t dt = (s && index < s->op_count) ? s->ops[index].dt_us : 0;
    pthread_mutex_unlock(&g_mu);
    return dt;
}

int32_t pulse_embedder_store_set_frame(int32_t handle, uint64_t hash, const uint8_t *rgba, uint64_t rgba_len, const uint8_t *json, uint64_t json_len) {
    pthread_mutex_lock(&g_mu);
    Slot *s = slot_of(handle);
    if (!s) {
        pthread_mutex_unlock(&g_mu);
        return -1;
    }
    uint8_t *rgba_copy = NULL;
    uint8_t *json_copy = NULL;
    if (rgba_len > 0) {
        rgba_copy = (uint8_t *)malloc((size_t)rgba_len);
        if (!rgba_copy) {
            pthread_mutex_unlock(&g_mu);
            return -3;
        }
        memcpy(rgba_copy, rgba, (size_t)rgba_len);
    }
    if (json_len > 0) {
        json_copy = (uint8_t *)malloc((size_t)json_len);
        if (!json_copy) {
            free(rgba_copy);
            pthread_mutex_unlock(&g_mu);
            return -3;
        }
        memcpy(json_copy, json, (size_t)json_len);
    }
    free(s->rgba);
    free(s->json);
    s->rgba = rgba_copy;
    s->rgba_len = rgba_len;
    s->json = json_copy;
    s->json_len = json_len;
    s->hash = hash;
    s->frame_ready = 1;
    pthread_mutex_unlock(&g_mu);
    return 0;
}

int32_t pulse_embedder_store_frame_ready(int32_t handle) {
    pthread_mutex_lock(&g_mu);
    Slot *s = slot_of(handle);
    int32_t ready = (s && s->frame_ready) ? 1 : 0;
    pthread_mutex_unlock(&g_mu);
    return ready;
}

uint64_t pulse_embedder_store_hash(int32_t handle) {
    pthread_mutex_lock(&g_mu);
    Slot *s = slot_of(handle);
    uint64_t hash = (s && s->frame_ready) ? s->hash : 0;
    pthread_mutex_unlock(&g_mu);
    return hash;
}

int32_t pulse_embedder_store_copy_rgba(int32_t handle, uint8_t *out, uint64_t out_len) {
    pthread_mutex_lock(&g_mu);
    Slot *s = slot_of(handle);
    if (!s) {
        pthread_mutex_unlock(&g_mu);
        return -1;
    }
    if (!s->frame_ready) {
        pthread_mutex_unlock(&g_mu);
        return -2;
    }
    int32_t n = copy_out(s->rgba, s->rgba_len, out, out_len);
    pthread_mutex_unlock(&g_mu);
    return n;
}

int32_t pulse_embedder_store_copy_json(int32_t handle, uint8_t *out, uint64_t out_len) {
    pthread_mutex_lock(&g_mu);
    Slot *s = slot_of(handle);
    if (!s) {
        pthread_mutex_unlock(&g_mu);
        return -1;
    }
    if (!s->frame_ready) {
        pthread_mutex_unlock(&g_mu);
        return -2;
    }
    int32_t n = copy_out(s->json, s->json_len, out, out_len);
    pthread_mutex_unlock(&g_mu);
    return n;
}

int32_t pulse_embedder_store_destroy(int32_t handle) {
    pthread_mutex_lock(&g_mu);
    Slot *s = slot_of(handle);
    if (!s) {
        pthread_mutex_unlock(&g_mu);
        return -1;
    }
    free(s->ops);
    free(s->rgba);
    free(s->json);
    memset(s, 0, sizeof(*s));
    pthread_mutex_unlock(&g_mu);
    return 0;
}
