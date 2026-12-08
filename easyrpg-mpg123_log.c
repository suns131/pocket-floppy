/* mkxp-z's build of mpg123 (reused here for MP3) reports through a log function pointer of mkxp-z's.
   Its messages are decoder chatter; here they go nowhere. */
#include <stdarg.h>
typedef void (*retro_log_printf_t)(int level, const char *fmt, ...);
static void quiet(int level, const char *fmt, ...) { (void)level; (void)fmt; }
retro_log_printf_t mkxp_retro_log_printf = quiet;
