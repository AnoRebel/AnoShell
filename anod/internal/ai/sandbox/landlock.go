package sandbox

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"strings"
	"syscall"
	"unsafe"

	"golang.org/x/sys/unix"
)

// Landlock closes what the mount namespace can't: bwrap shares the network
// namespace (the agent needs its model's API), and with it the abstract UNIX
// sockets (Xwayland's @/tmp/.X11-unix/X0, kitty's remote control, …). The
// helper below runs inside bwrap, restricts itself and then execs the agent:
//
//   - LANDLOCK_SCOPE_ABSTRACT_UNIX_SOCKET (ABI 6): no connecting to an
//     abstract socket made outside the sandbox (EPERM);
//   - LANDLOCK_SCOPE_SIGNAL (ABI 6): no signals to processes outside it;
//   - LANDLOCK_ACCESS_FS_RESOLVE_UNIX (ABI 9) handled with one exception, the
//     folders of the sockets bound in (pi's approval socket): no connecting to
//     any other path socket made outside the sandbox (EACCES). On ABI 6-8,
//     Profile.Args hides the path sockets it finds instead (sockets.go).
//
// Sockets the agent makes itself (a dev server) stay reachable for it.

// MinABI is the Landlock ABI the wall needs (scoped abstract sockets).
const MinABI = 6

// ResolveUnixABI is the first ABI with LANDLOCK_ACCESS_FS_RESOLVE_UNIX.
const ResolveUnixABI = 9

const (
	execEnv = "ANOSHELL_SANDBOX_EXEC" // set: this process is the in-sandbox helper
	unixEnv = "ANOSHELL_SANDBOX_UNIX" // folders whose sockets stay reachable (one per line)
)

// ABI is the running kernel's Landlock ABI (0 = none or disabled).
func ABI() int {
	n, _, errno := unix.Syscall(unix.SYS_LANDLOCK_CREATE_RULESET, 0, 0, unix.LANDLOCK_CREATE_RULESET_VERSION)
	if errno != 0 {
		return 0
	}
	return int(n)
}

// Helper is the executable bound into the sandbox that restricts itself and
// execs the command (anod itself; a test binary in tests). Its main must call
// MaybeExec first.
var Helper = func() (string, error) {
	p, err := os.Executable()
	if err != nil {
		return "", err
	}
	return filepath.EvalSymlinks(p)
}

// MaybeExec: when this process was started as the in-sandbox helper, it
// restricts itself with Landlock and execs the command; it never returns
// then (a failure exits 126 with the reason on stderr). Otherwise it returns
// at once. Call it first thing in main (and in TestMain).
func MaybeExec() {
	if os.Getenv(execEnv) != "1" {
		return
	}
	allow := os.Getenv(unixEnv)
	os.Unsetenv(execEnv)
	os.Unsetenv(unixEnv)
	fail := func(format string, a ...any) {
		fmt.Fprintf(os.Stderr, Unavailable+format+"\n", a...)
		os.Exit(126)
	}
	if len(os.Args) < 2 {
		fail("nothing to run")
	}
	path, err := exec.LookPath(os.Args[1])
	if err != nil {
		fail("%v", err)
	}
	// Landlock and no-new-privs are per thread; execve keeps the calling
	// thread's, so restrict and exec on one locked thread.
	runtime.LockOSThread()
	if err := restrict(strings.Split(allow, "\n")); err != nil {
		fail("%v", err)
	}
	err = syscall.Exec(path, os.Args[1:], os.Environ())
	fail("%s: %v", os.Args[1], err)
}

// restrict applies the wall's Landlock domain to the calling thread.
func restrict(allowUnix []string) error {
	abi := ABI()
	if abi < MinABI {
		return fmt.Errorf("Landlock ABI %d (needs %d)", abi, MinABI)
	}
	attr := struct{ fs, net, scoped uint64 }{scoped: unix.LANDLOCK_SCOPE_ABSTRACT_UNIX_SOCKET | unix.LANDLOCK_SCOPE_SIGNAL}
	if abi >= ResolveUnixABI {
		attr.fs = unix.LANDLOCK_ACCESS_FS_RESOLVE_UNIX
	}
	fd, _, errno := unix.Syscall(unix.SYS_LANDLOCK_CREATE_RULESET, uintptr(unsafe.Pointer(&attr)), unsafe.Sizeof(attr), 0)
	if errno != 0 {
		return fmt.Errorf("landlock_create_ruleset: %v", errno)
	}
	defer unix.Close(int(fd))
	if abi >= ResolveUnixABI {
		for _, d := range allowUnix {
			if d == "" {
				continue
			}
			dfd, err := unix.Open(d, unix.O_PATH|unix.O_CLOEXEC, 0)
			if err != nil {
				return fmt.Errorf("%s: %v", d, err)
			}
			rule := unix.LandlockPathBeneathAttr{Allowed_access: unix.LANDLOCK_ACCESS_FS_RESOLVE_UNIX, Parent_fd: int32(dfd)}
			_, _, errno := unix.Syscall6(unix.SYS_LANDLOCK_ADD_RULE, fd, unix.LANDLOCK_RULE_PATH_BENEATH, uintptr(unsafe.Pointer(&rule)), 0, 0, 0)
			unix.Close(dfd)
			if errno != 0 {
				return fmt.Errorf("landlock_add_rule %s: %v", d, errno)
			}
		}
	}
	if err := unix.Prctl(unix.PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0); err != nil {
		return fmt.Errorf("no_new_privs: %v", err)
	}
	if _, _, errno := unix.Syscall(unix.SYS_LANDLOCK_RESTRICT_SELF, fd, 0, 0); errno != 0 {
		return fmt.Errorf("landlock_restrict_self: %v", errno)
	}
	return nil
}
