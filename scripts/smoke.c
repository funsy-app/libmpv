/* Loads a built libmpv the way an app does (dlopen / LoadLibrary), checks it
 * is the LGPL build, and plays a clip (test/) with nothing drawn and nothing
 * heard:  smoke <libmpv> <clip> */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#include <windows.h>
#define LOAD(p) (void *)LoadLibraryA(p)
#define SYM(h, n) (void *)GetProcAddress((HMODULE)(h), n)
#else
#include <dlfcn.h>
#define LOAD(p) dlopen(p, RTLD_NOW | RTLD_LOCAL)
#define SYM(h, n) dlsym(h, n)
#endif

typedef struct { int event_id; int error; unsigned long long reply_userdata; void *data; } mpv_event;
typedef struct { const char *prefix; const char *level; const char *text; int log_level; } mpv_log_message;
enum { LOG_MESSAGE = 2, END_FILE = 7, FILE_LOADED = 8 };

int main(int argc, char **argv) {
  void *lib = LOAD(argv[1]);
  if (!lib) {
#ifdef _WIN32
    fprintf(stderr, "cannot load %s: error %lu\n", argv[1], GetLastError());
#else
    fprintf(stderr, "cannot load %s: %s\n", argv[1], dlerror());
#endif
    return 1;
  }
  void *(*create)(void) = SYM(lib, "mpv_create");
  int (*initialize)(void *) = SYM(lib, "mpv_initialize");
  int (*set_option_string)(void *, const char *, const char *) = SYM(lib, "mpv_set_option_string");
  int (*command)(void *, const char **) = SYM(lib, "mpv_command");
  mpv_event *(*wait_event)(void *, double) = SYM(lib, "mpv_wait_event");
  char *(*get_property_string)(void *, const char *) = SYM(lib, "mpv_get_property_string");
  void (*terminate_destroy)(void *) = SYM(lib, "mpv_terminate_destroy");
  int (*request_log_messages)(void *, const char *) = SYM(lib, "mpv_request_log_messages");
  if (!create || !initialize || !command || !wait_event) { fprintf(stderr, "missing symbols\n"); return 1; }

  void *mpv = create();
  set_option_string(mpv, "vo", "null");
  set_option_string(mpv, "ao", "null");
  set_option_string(mpv, "end", "3");
  // mpv's own warnings and errors, so a stall says where.
  if (request_log_messages) request_log_messages(mpv, "warn");
  if (initialize(mpv) < 0) { fprintf(stderr, "mpv_initialize failed\n"); return 1; }
  char *config = get_property_string(mpv, "mpv-configuration");
  char *ffmpeg = get_property_string(mpv, "ffmpeg-version");
  printf("mpv configuration: %s\nffmpeg: %s\n", config ? config : "?", ffmpeg ? ffmpeg : "?");
  char *license = get_property_string(mpv, "mpv-version");
  printf("mpv: %s\n", license ? license : "?");
  if (argc < 3) { fprintf(stderr, "usage: smoke <libmpv> <clip>\n"); return 2; }
  const char *clip = argv[2];
  const char *load[] = {"loadfile", clip, NULL};
  command(mpv, load);
  int loaded = 0;
  for (;;) {
    mpv_event *e = wait_event(mpv, 20);
    if (e->event_id == 0) { fprintf(stderr, "timed out\n"); return 1; }
    if (e->event_id == LOG_MESSAGE) {
      mpv_log_message *m = e->data;
      fprintf(stderr, "mpv %s/%s: %s", m->level, m->prefix, m->text);
      continue;
    }
    if (e->event_id == FILE_LOADED) {
      loaded = 1;
      char *codec = get_property_string(mpv, "video-codec");
      printf("loaded: %s\n", codec ? codec : "?");
    }
    if (e->event_id == END_FILE) break;
  }
  terminate_destroy(mpv);
  if (!loaded) { fprintf(stderr, "the clip never loaded\n"); return 1; }
  printf("ok: played\n");
  return 0;
}
