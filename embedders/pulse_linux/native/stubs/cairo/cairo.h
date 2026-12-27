/* Minimal Cairo stub header for syntax-checking the GTK3/Cairo host path on
 * hosts without Cairo installed (macOS). Types and signatures only — no
 * function bodies. This is NOT a usable Cairo implementation; live window
 * execution requires the real library. See docs/evidence/T-029.md.
 *
 * Mirrors the subset of cairo.h used by embedders/pulse_linux/native/linux_host.c.
 */

#ifndef PULSE_LINUX_CAIRO_STUB_H
#define PULSE_LINUX_CAIRO_STUB_H

typedef struct _cairo_surface cairo_surface_t;
typedef struct _cairo cairo_t;

/* cairo_format_t (subset; CAIRO_FORMAT_ARGB32 is the value the host uses). */
typedef enum _cairo_format {
  CAIRO_FORMAT_INVALID = -1,
  CAIRO_FORMAT_ARGB32 = 0,
  CAIRO_FORMAT_RGB24 = 1,
  CAIRO_FORMAT_A8 = 2,
  CAIRO_FORMAT_A1 = 3,
  CAIRO_FORMAT_RGB16_565 = 4,
  CAIRO_FORMAT_RGB30 = 5,
} cairo_format_t;

int cairo_format_stride_for_width(cairo_format_t format, int width);
cairo_surface_t *cairo_image_surface_create(cairo_format_t format, int width,
                                            int height);
unsigned char *cairo_image_surface_get_data(cairo_surface_t *surface);
void cairo_surface_mark_dirty(cairo_surface_t *surface);
void cairo_surface_destroy(cairo_surface_t *surface);
void cairo_surface_set_device_scale(cairo_surface_t *surface, double x_scale,
                                    double y_scale);
void cairo_set_source_surface(cairo_t *cr, cairo_surface_t *surface, double x,
                              double y);
void cairo_paint(cairo_t *cr);

#endif /* PULSE_LINUX_CAIRO_STUB_H */
