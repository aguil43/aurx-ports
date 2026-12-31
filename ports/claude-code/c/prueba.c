/* Comprueba lo que aurx.c añade a musl. Con SIGSYS enviado a sí mismo, que es lo que hace una llamada prohibida. */
#define _GNU_SOURCE
#include <arpa/inet.h>
#include <errno.h>
#include <ifaddrs.h>
#include <netdb.h>
#include <pwd.h>
#include <pthread.h>
#include <signal.h>
#include <stdio.h>
#include <string.h>
#include <sys/syscall.h>
#include <unistd.h>

static void forbidden_call(const char *where)
{
	siginfo_t info = { .si_signo = SIGSYS, .si_code = 1 };
	errno = 0;
	long r = syscall(SYS_rt_tgsigqueueinfo, getpid(), syscall(SYS_gettid), SIGSYS, &info);
	printf("sigsys %s: %ld %s\n", where, r, strerror(errno));
}

static void *thread(void *unused)
{
	forbidden_call("en un hilo");
	return unused;
}

int main(int argc, char **argv)
{
	char exe[4096] = "";
	readlink("/proc/self/exe", exe, sizeof exe - 1);
	printf("argv0 %s exe %s\n", argv[0], strrchr(exe, '/'));
	forbidden_call("normal");
	sigset_t all;
	sigfillset(&all);
	sigprocmask(SIG_BLOCK, &all, 0);
	signal(SIGSYS, SIG_DFL);
	forbidden_call("con todo bloqueado");
	pthread_t t;
	pthread_create(&t, 0, thread, 0);
	pthread_join(t, 0);
	struct passwd *user = getpwuid(getuid());
	printf("usuario %s\n", user ? user->pw_shell : "no");
	for (int i = 1; i < argc; i++) {
		struct addrinfo *list = 0, hints = { .ai_socktype = SOCK_STREAM };
		int r = getaddrinfo(argv[i], "443", &hints, &list);
		printf("%s:", argv[i]);
		if (r) printf(" %s", gai_strerror(r));
		for (struct addrinfo *a = list; a; a = a->ai_next) {
			char text[64] = "";
			getnameinfo(a->ai_addr, a->ai_addrlen, text, sizeof text, 0, 0, NI_NUMERICHOST);
			printf(" %s", text);
		}
		puts("");
	}
	return 0;
}
