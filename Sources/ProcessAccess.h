#include <libproc.h>
#include <sys/resource.h>

// libproc uses a void ** for every revision of rusage_info.
static inline int takt_read_usage(int pid, struct rusage_info_v2 *usage) {
    return proc_pid_rusage(pid, RUSAGE_INFO_V2, (rusage_info_t *)usage);
}
