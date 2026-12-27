/* Minimal GTK3/GDK stub header for syntax-checking the GTK3/Cairo host path on
 * hosts without GTK3 installed (macOS). Types, macros, constants and function
 * signatures only — no function bodies. This is NOT a usable GTK implementation;
 * live window execution requires the real library. See docs/evidence/T-029.md.
 *
 * Mirrors the subset of gtk/gtk.h (and gdk/gdk.h) used by
 * embedders/pulse_linux/native/linux_host.c.
 */

#ifndef PULSE_LINUX_GTK_STUB_H
#define PULSE_LINUX_GTK_STUB_H

/* GLib basic types (glib/gtypes.h). */
typedef int gboolean;
typedef int gint;
typedef unsigned int guint;
typedef unsigned long gulong;
typedef void *gpointer;
typedef const void *gconstpointer;
typedef char gchar;
typedef unsigned char guchar;
typedef double gdouble;
typedef float gfloat;
typedef signed long long gint64;
typedef unsigned long long guint64;
typedef unsigned int guint32;
typedef signed int gint32;

#define TRUE ((gboolean)1)
#define FALSE ((gboolean)0)
#ifndef NULL
#define NULL ((void *)0)
#endif

/* GClosure callback (gobject/gclosure.h). */
typedef void (*GCallback)(void);
#define G_CALLBACK(f) ((GCallback)(f))

/* Widget object types (gtk/gtkwidget.h et al). */
typedef struct _GtkWidget GtkWidget;
typedef struct _GtkWindow GtkWindow;
typedef struct _GtkContainer GtkContainer;
typedef struct _GtkDrawingArea GtkDrawingArea;

/* Cast macros (plain casts: the stub has no GType system). */
#define GTK_WINDOW(obj) ((GtkWindow *)(obj))
#define GTK_CONTAINER(obj) ((GtkContainer *)(obj))

/* gtk/gtkenums.h: window type and the GDK button event types the host reads. */
typedef enum {
  GTK_WINDOW_TOPLEVEL
} GtkWindowType;

typedef enum {
  GDK_NOTHING = -1,
  GDK_DELETE = 0,
  GDK_DESTROY = 1,
  GDK_EXPOSE = 2,
  GDK_MOTION_NOTIFY = 3,
  GDK_BUTTON_PRESS = 4,
  GDK_DOUBLE_BUTTON_PRESS = 5,
  GDK_TRIPLE_BUTTON_PRESS = 6,
  GDK_BUTTON_RELEASE = 7,
} GdkEventType;

typedef enum {
  GDK_BUTTON_PRESS_MASK = 1 << 9,
  GDK_BUTTON_RELEASE_MASK = 1 << 10,
} GdkEventMask;

/* GDK event structs (gdk/gdkevents.h): the host only reads type/x/y/time on
 * button events and width/height on configure events. */
typedef struct _GdkEventAny GdkEventAny;
typedef struct _GdkEventButton GdkEventButton;
typedef struct _GdkEventConfigure GdkEventConfigure;

struct _GdkEventButton {
  GdkEventType type;
  gdouble x;
  gdouble y;
  guint32 time;
};

struct _GdkEventConfigure {
  GdkEventType type;
  gint width;
  gint height;
};

/* gtk/gtkmain.h */
void gtk_init(int *argc, char ***argv);
void gtk_main(void);
void gtk_main_quit(void);

/* gtk/gtkwindow.h */
GtkWidget *gtk_window_new(GtkWindowType type);
void gtk_window_set_title(GtkWindow *window, const gchar *title);
void gtk_window_set_default_size(GtkWindow *window, gint width, gint height);

/* gtk/gtkdrawingarea.h + gtk/gtkwidget.h */
GtkWidget *gtk_drawing_area_new(void);
void gtk_widget_set_can_focus(GtkWidget *widget, gboolean can_focus);
void gtk_widget_add_events(GtkWidget *widget, gint events);
void gtk_widget_show_all(GtkWidget *widget);
void gtk_widget_queue_draw(GtkWidget *widget);
gint gtk_widget_get_scale_factor(GtkWidget *widget);

/* gtk/gtkcontainer.h */
void gtk_container_add(GtkContainer *container, GtkWidget *widget);

/* gobject/gsignal.h */
gulong g_signal_connect(gpointer instance, const gchar *detailed_signal,
                        GCallback c_handler, gpointer data);

#endif /* PULSE_LINUX_GTK_STUB_H */
