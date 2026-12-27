/*
 * Pulse Linux desktop embedder — GTK3/Cairo C host over the pulse_embedder_abi.
 *
 * Copyright 2014 The Flutter Authors. All rights reserved.
 * Use of this source code is governed by a BSD-style license that can be
 * found in the LICENSE file (see THIRD_PARTY_NOTICES.md).
 *
 * This file is the native counterpart of the pure-Blood `pulse_linux`
 * translation layer. It plays the role of Flutter's Linux embedder
 * (shell/platform/linux/fl_view.cc + fl_compositor_software.cc): a host opens a
 * window, sends pointer events, pumps frames, presents the software-rasterized
 * RGBA surface, reads the semantics tree, and destroys the engine.
 *
 * Two drivers share one file:
 *
 *   - run_headless(): a pure ABI lifecycle check (create -> pump -> tap ->
 *     copy RGBA + semantics JSON -> destroy). It links only against the
 *     pulse_embedder_abi static library and runs on any host, including macOS
 *     (no GTK required). This is the syntax/behaviour check exercised by
 *     native/verify_host.sh on the macOS development host.
 *
 *   - run_gtk(): a real GTK3 window (compiled when HAVE_GTK3 is defined) that
 *     presents the RGBA surface through Cairo and forwards GDK pointer events.
 *     Live GTK3 execution is UNTESTED on the macOS host (no GTK3/Cairo
 *     installed); it is compiled and run on a Linux machine via CMake.
 *
 * GTK window limitations (see docs/evidence/T-029.md):
 *
 *   - KEY EVENTS ARE NOT FORWARDED. The pulse_embedder_abi exposes only
 *     pulse_embedder_send_pointer; it has no key entry point, so the GTK window
 *     cannot route GDK key events into the engine. The keysym -> logical key /
 *     character translation is instead exercised by the pure-Blood
 *     pulse_linux host (gdk_keysym_to_logical_key in keysyms.blood, tested in
 *     linux_tests.blood). Named replacement task: add pulse_embedder_send_key
 *     to the ABI and connect GtkWidget::key-press-event / key-release-event.
 *
 *   - NO NATIVE ATK OBJECTS ARE PUBLISHED. The ATK role/state mapping
 *     (atk.blood) runs in pure Blood and is driven by the simulated
 *     LinuxEmbedderHost; the GTK window reads the engine's semantics JSON only
 *     through pulse_embedder_copy_semantics_json in the headless driver and
 *     does not register AtkObject implementations with the accessibility bus.
 *     Named replacement task: wrap each semantics node in an AtkObject and
 *     expose it via gtk_widget_get_accessible.
 */

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "pulse_embedder_abi.h"

#ifdef HAVE_GTK3
#include <gtk/gtk.h>
#include <cairo/cairo.h>
#endif

/* FlutterPointerPhase (engine/src/flutter/shell/platform/embedder/embedder.h). */
enum {
  PHASE_CANCEL = 0,
  PHASE_UP = 1,
  PHASE_DOWN = 2,
  PHASE_MOVE = 3,
};

/* Counter geometry from reference/traces/fixtures/counter_tap_trace.json. */
static const uint32_t VIEW_WIDTH = 800;
static const uint32_t VIEW_HEIGHT = 600;
static const double BUTTON_X = 400.0;
static const double BUTTON_Y = 307.0;

static int g_failures = 0;

#define CHECK(cond, ...)                                \
  do {                                                  \
    if (cond) {                                         \
      printf("PASS ");                                  \
    } else {                                            \
      printf("FAIL ");                                  \
      g_failures += 1;                                  \
    }                                                   \
    printf(__VA_ARGS__);                                \
    printf("\n");                                       \
  } while (0)

/* Read the semantics JSON with the two-call size protocol (probe, then copy). */
static char *read_semantics(int32_t handle) {
  int32_t need = pulse_embedder_copy_semantics_json(handle, NULL, 0);
  if (need <= 0) {
    return NULL;
  }
  char *buf = (char *)malloc((size_t)need + 1);
  if (!buf) {
    return NULL;
  }
  int32_t got = pulse_embedder_copy_semantics_json(handle, (uint8_t *)buf,
                                                  (size_t)need);
  if (got != need) {
    free(buf);
    return NULL;
  }
  buf[need] = '\0';
  return buf;
}

/* Read the RGBA surface with the two-call size protocol. */
static uint8_t *read_rgba(int32_t handle, int32_t *out_len) {
  int32_t need = pulse_embedder_copy_rgba(handle, NULL, 0);
  if (need <= 0) {
    return NULL;
  }
  uint8_t *buf = (uint8_t *)malloc((size_t)need);
  if (!buf) {
    return NULL;
  }
  int32_t got = pulse_embedder_copy_rgba(handle, buf, (size_t)need);
  if (got != need) {
    free(buf);
    return NULL;
  }
  *out_len = need;
  return buf;
}

/* ------------------------------------------------------------------------- */
/* Headless ABI driver (always compiled; runs on macOS and Linux).           */
/* ------------------------------------------------------------------------- */

static int run_headless(void) {
  int32_t h = pulse_embedder_create(VIEW_WIDTH, VIEW_HEIGHT);
  CHECK(h > 0, "create(800, 600) -> handle %d", h);
  CHECK(pulse_embedder_create(0, 600) < 0, "create(0, 600) rejected");

  int32_t painted = pulse_embedder_pump_frame(h, 0);
  CHECK(painted == 1, "pump_frame(first) -> %d (new frame)", painted);
  uint64_t hash0 = pulse_embedder_surface_hash(h);
  CHECK(hash0 != 0, "hash0 = 0x%016llx", (unsigned long long)hash0);

  char *json0 = read_semantics(h);
  CHECK(json0 && strstr(json0, "\"value\":\"0\"") != NULL,
        "semantics0 has value \"0\"");
  CHECK(json0 && strstr(json0, "Increment") != NULL,
        "semantics0 has Increment button");
  if (json0) {
    printf("     semantics0 = %s\n", json0);
  }

  int32_t rgba_len = 0;
  uint8_t *rgba = read_rgba(h, &rgba_len);
  CHECK(rgba_len == (int32_t)(VIEW_WIDTH * VIEW_HEIGHT * 4),
        "copy_rgba -> %d bytes", rgba_len);

  /* Tap the increment button, then pump and observe the counter change. */
  CHECK(pulse_embedder_send_pointer(h, PHASE_DOWN, BUTTON_X, BUTTON_Y, 1000) == 0,
        "send_pointer(kDown, 400, 307)");
  CHECK(pulse_embedder_send_pointer(h, PHASE_UP, BUTTON_X, BUTTON_Y, 2000) == 0,
        "send_pointer(kUp, 400, 307)");
  painted = pulse_embedder_pump_frame(h, 16667);
  CHECK(painted == 1, "pump_frame(after tap) -> %d", painted);
  uint64_t hash1 = pulse_embedder_surface_hash(h);
  CHECK(hash1 != hash0, "surface hash changed after tap");

  char *json1 = read_semantics(h);
  CHECK(json1 && strstr(json1, "\"value\":\"1\"") != NULL,
        "semantics1 has value \"1\"");
  if (json1) {
    printf("     semantics1 = %s\n", json1);
  }

  CHECK(pulse_embedder_send_pointer(h, 99, BUTTON_X, BUTTON_Y, 0) < 0,
        "send_pointer(unknown phase) rejected");

  CHECK(pulse_embedder_destroy(h) == 0, "destroy(%d)", h);
  CHECK(pulse_embedder_destroy(h) < 0, "destroy(destroyed) -> error");

  free(json0);
  free(json1);
  free(rgba);
  return g_failures;
}

/* ------------------------------------------------------------------------- */
/* GTK3/Cairo window driver (compiled only when HAVE_GTK3 is defined).       */
/* ------------------------------------------------------------------------- */

#ifdef HAVE_GTK3

typedef struct {
  GtkWidget *window;
  GtkWidget *drawing_area;
  int32_t engine_handle;
  /* Physical size of the engine (== the create() size, updated on resize). */
  uint32_t engine_width;
  uint32_t engine_height;
  /* Retained software frame, the analogue of FlCompositorSoftware.surface:
   * presented on every draw even when the engine has no new frame. */
  cairo_surface_t *frame_surface;
} Host;

/* Convert straight RGBA (R,G,B,A per pixel) to Cairo CAIRO_FORMAT_ARGB32,
 * whose little-endian memory order is B,G,R,A. The counter frame is opaque, so
 * straight and premultiplied alpha coincide. */
static cairo_surface_t *surface_from_rgba(const uint8_t *rgba, uint32_t width,
                                          uint32_t height) {
  int stride = cairo_format_stride_for_width(CAIRO_FORMAT_ARGB32, (int)width);
  cairo_surface_t *surface =
      cairo_image_surface_create(CAIRO_FORMAT_ARGB32, (int)width, (int)height);
  uint8_t *data = cairo_image_surface_get_data(surface);
  for (uint32_t y = 0; y < height; y++) {
    for (uint32_t x = 0; x < width; x++) {
      uint32_t i = y * width + x;
      uint32_t *dst = (uint32_t *)(data + (size_t)y * (size_t)stride) + x;
      *dst = ((uint32_t)rgba[i * 4 + 3] << 24) |
             ((uint32_t)rgba[i * 4 + 0] << 16) |
             ((uint32_t)rgba[i * 4 + 1] << 8) | ((uint32_t)rgba[i * 4 + 2]);
    }
  }
  cairo_surface_mark_dirty(surface);
  return surface;
}

/* Refresh the retained software frame from the engine's latest RGBA frame.
 * Mirrors FlCompositorSoftware.present_layers: the host keeps the frame alive
 * and re-presents it on every draw until the next one arrives. */
static void host_set_frame(Host *host) {
  int32_t len = 0;
  uint8_t *rgba = read_rgba(host->engine_handle, &len);
  if (!rgba) {
    return;
  }
  cairo_surface_t *surface =
      surface_from_rgba(rgba, host->engine_width, host->engine_height);
  free(rgba);
  if (surface == NULL) {
    return;
  }
  if (host->frame_surface != NULL) {
    cairo_surface_destroy(host->frame_surface);
  }
  host->frame_surface = surface;
}

/* Pump the engine; if a new frame was painted, refresh the retained surface,
 * then present it into the draw handler's cairo_t. This mirrors
 * fl_compositor_software_render (fl_compositor_software.cc): paint the
 * retained surface into the supplied `cr`, and paint nothing before the first
 * frame arrives. A redraw with no new engine frame re-presents the retained
 * surface instead of leaving the widget unpainted. */
static void present_frame(Host *host, cairo_t *cr) {
  if (pulse_embedder_pump_frame(host->engine_handle, 16667) == 1) {
    host_set_frame(host);
  }
  if (host->frame_surface == NULL) {
    return;
  }
  /* The retained surface is at physical resolution; scale it to the logical
   * drawing area (fl_compositor_software.cc sets device_scale before
   * cairo_set_source_surface / cairo_paint). */
  gint scale = gtk_widget_get_scale_factor(host->drawing_area);
  cairo_surface_set_device_scale(host->frame_surface, scale, scale);
  cairo_set_source_surface(cr, host->frame_surface, 0.0, 0.0);
  cairo_paint(cr);
}

static gboolean on_draw(GtkWidget *widget, cairo_t *cr, gpointer data) {
  (void)widget;
  present_frame((Host *)data, cr);
  return TRUE;
}

static gboolean on_button(GtkWidget *widget, GdkEventButton *event,
                          gpointer data) {
  Host *host = (Host *)data;
  int phase;
  if (event->type == GDK_BUTTON_PRESS) {
    phase = PHASE_DOWN;
  } else if (event->type == GDK_BUTTON_RELEASE) {
    phase = PHASE_UP;
  } else {
    /* Flutter ignores double and triple click events
     * (fl_view.cc button_press_event_cb: returns FALSE for
     * GDK_DOUBLE_BUTTON_PRESS / GDK_TRIPLE_BUTTON_PRESS). */
    return TRUE;
  }
  /* Pointer coordinates are physical pixels (fl_view.cc multiplies by
   * gtk_widget_get_scale_factor before dispatching). */
  gint scale = gtk_widget_get_scale_factor(widget);
  pulse_embedder_send_pointer(host->engine_handle, phase, event->x * scale,
                              event->y * scale, (int64_t)event->time * 1000);
  gtk_widget_queue_draw(host->drawing_area);
  return TRUE;
}

/* The pulse_embedder_abi exposes create/destroy but no resize entry point, so a
 * geometry change tears the engine down and recreates it at the new physical
 * size. Flutter instead sends a new FlutterWindowMetricsEvent (fl_view.cc);
 * Pulse documents this recreate (the counter resets to the count-0 frame) as a
 * deviation, and it is the only way to avoid overreading the old RGBA buffer. */
static void host_resize(Host *host, uint32_t width, uint32_t height) {
  if (host->engine_handle > 0) {
    pulse_embedder_destroy(host->engine_handle);
    host->engine_handle = 0;
  }
  if (host->frame_surface != NULL) {
    cairo_surface_destroy(host->frame_surface);
    host->frame_surface = NULL;
  }
  host->engine_handle = pulse_embedder_create(width, height);
  host->engine_width = width;
  host->engine_height = height;
}

static gboolean on_configure(GtkWidget *widget, GdkEventConfigure *event,
                             gpointer data) {
  Host *host = (Host *)data;
  /* The engine viewport is physical pixels; GTK's allocation is logical, so
   * multiply by the scale factor (fl_view.cc handle_geometry_changed sends
   * width/height * gtk_widget_get_scale_factor). */
  gint scale = gtk_widget_get_scale_factor(widget);
  uint32_t width = (uint32_t)event->width * (uint32_t)scale;
  uint32_t height = (uint32_t)event->height * (uint32_t)scale;
  if (width == 0 || height == 0) {
    return TRUE;
  }
  if (width != host->engine_width || height != host->engine_height) {
    host_resize(host, width, height);
  }
  gtk_widget_queue_draw(host->drawing_area);
  return TRUE;
}

static void on_destroy(GtkWidget *widget, gpointer data) {
  (void)widget;
  Host *host = (Host *)data;
  if (host->frame_surface != NULL) {
    cairo_surface_destroy(host->frame_surface);
    host->frame_surface = NULL;
  }
  if (host->engine_handle > 0) {
    pulse_embedder_destroy(host->engine_handle);
    host->engine_handle = 0;
  }
  gtk_main_quit();
}

static int run_gtk(int argc, char **argv) {
  gtk_init(&argc, &argv);

  Host host = {0};
  host.engine_width = VIEW_WIDTH;
  host.engine_height = VIEW_HEIGHT;

  host.window = gtk_window_new(GTK_WINDOW_TOPLEVEL);
  gtk_window_set_title(GTK_WINDOW(host.window), "Pulse (Linux)");
  gtk_window_set_default_size(GTK_WINDOW(host.window), (gint)VIEW_WIDTH,
                              (gint)VIEW_HEIGHT);

  host.drawing_area = gtk_drawing_area_new();
  gtk_widget_set_can_focus(host.drawing_area, TRUE);
  gtk_container_add(GTK_CONTAINER(host.window), host.drawing_area);
  gtk_widget_add_events(host.drawing_area,
                        GDK_BUTTON_PRESS_MASK | GDK_BUTTON_RELEASE_MASK);

  g_signal_connect(host.drawing_area, "draw", G_CALLBACK(on_draw), &host);
  g_signal_connect(host.drawing_area, "button-press-event",
                   G_CALLBACK(on_button), &host);
  g_signal_connect(host.drawing_area, "button-release-event",
                   G_CALLBACK(on_button), &host);
  g_signal_connect(host.drawing_area, "configure-event",
                   G_CALLBACK(on_configure), &host);
  g_signal_connect(host.window, "destroy", G_CALLBACK(on_destroy), &host);

  host.engine_handle = pulse_embedder_create(VIEW_WIDTH, VIEW_HEIGHT);
  if (host.engine_handle <= 0) {
    fprintf(stderr, "pulse_embedder_create(%u, %u) failed: %d\n", VIEW_WIDTH,
            VIEW_HEIGHT, host.engine_handle);
    return 1;
  }

  gtk_widget_show_all(host.window);
  gtk_main();
  return 0;
}

#endif /* HAVE_GTK3 */

int main(int argc, char **argv) {
  int gtk_mode = 0;
  for (int i = 1; i < argc; i++) {
    if (strcmp(argv[i], "--gtk") == 0) {
      gtk_mode = 1;
    }
  }

#ifdef HAVE_GTK3
  if (gtk_mode) {
    return run_gtk(argc, argv);
  }
#else
  (void)gtk_mode;
#endif

  int failures = run_headless();
  if (failures != 0) {
    printf("LINUX HOST HEADLESS CHECK FAILED: %d failure(s)\n", failures);
    return 1;
  }
  printf("LINUX HOST HEADLESS CHECK OK\n");
  return 0;
}
