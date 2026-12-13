#include <libproc.h>
#include <mach/mach_time.h>
#include <sys/resource.h>
#include <unistd.h>
#include <stdlib.h>
#include <stdio.h>
#include <string.h>

static struct rusage_info_v2 sample(int pid) {
    struct rusage_info_v2 result = {0};
    if (proc_pid_rusage(pid, RUSAGE_INFO_V2, (rusage_info_t *)&result) < 0) {
        perror("proc_pid_rusage");
        exit(1);
    }
    return result;
}

int main(int argc, char **argv) {
    if (argc != 2) return 1;
    int pid = atoi(argv[1]);
    char name[256] = {0};
    if (proc_name(pid, name, sizeof(name)) <= 0 || strcmp(name, "Takt") != 0) {
        fprintf(stderr, "Expected the PID of Takt\n");
        return 2;
    }
    mach_timebase_info_data_t base;
    mach_timebase_info(&base);
    double perTick = (double)base.numer / base.denom / 1e9;
    uint64_t start = mach_absolute_time();
    struct rusage_info_v2 first = sample(pid);
    printf("mach timebase %u/%u, start footprint %.2f MiB, resident %.2f MiB\n", base.numer, base.denom, first.ri_phys_footprint/1048576., first.ri_resident_size/1048576.);
    fflush(stdout);
    for (int i = 0; i < 12; ++i) {
        sleep(5);
        struct rusage_info_v2 end = sample(pid);
        if (end.ri_proc_start_abstime != first.ri_proc_start_abstime) return 3;
        uint64_t elapsed = mach_absolute_time() - start;
        uint64_t cpu = (end.ri_user_time-first.ri_user_time) + (end.ri_system_time-first.ri_system_time);
        printf("%.2fs  %.3fms CPU  %.4f%% of a core  %.2f MiB footprint  %.2f MiB resident  %llu interrupt wakeups  %llu disk bytes written\n",
            elapsed * perTick, cpu * perTick * 1000, 100.*cpu/elapsed,
            end.ri_phys_footprint/1048576., end.ri_resident_size/1048576.,
            end.ri_interrupt_wkups-first.ri_interrupt_wkups, end.ri_diskio_byteswritten-first.ri_diskio_byteswritten);
        fflush(stdout);
    }
}
