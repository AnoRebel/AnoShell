package approve

import (
	"context"
	"os"
	"path/filepath"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	"ano/anod/internal/ai"
)

// fs: home/ (with notes.txt, proj/, a link to /etc, a link to proj), a chat
// folder outside home (work/), and outside/ with a link into home.
func layout(t *testing.T) (home, work, outside string) {
	root, err := filepath.EvalSymlinks(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	home, work, outside = filepath.Join(root, "home"), filepath.Join(root, "work"), filepath.Join(root, "outside")
	for _, d := range []string{home + "/proj/sub", work, outside} {
		os.MkdirAll(d, 0o755)
	}
	for _, f := range []string{home + "/notes.txt", home + "/proj/a.go", work + "/w.txt", outside + "/secret", root + "/x"} {
		os.WriteFile(f, []byte("x"), 0o644)
	}
	for _, d := range []string{home + "/.ssh", home + "/.pi/agent", home + "/proj/app", home + "/.config/gh"} {
		os.MkdirAll(d, 0o700)
	}
	for _, f := range []string{home + "/.ssh/id_ed25519", home + "/.ssh/authorized_keys", home + "/.pi/agent/auth.json", home + "/.pi/agent/settings.json", home + "/proj/app/.env.local", home + "/.config/gh/hosts.yml"} {
		os.WriteFile(f, []byte("x"), 0o600)
	}
	os.Symlink(home+"/.ssh", home+"/proj/keys")
	os.Symlink(home+"/.ssh/authorized_keys", home+"/proj/ak")
	os.Symlink("/etc", home+"/etc-link")
	os.Symlink(home+"/proj", home+"/proj-link")
	os.Symlink(outside, home+"/out-link")
	os.Symlink(home+"/proj/sub", outside+"/into-home")
	return
}

func TestRules(t *testing.T) {
	home, work, outside := layout(t)
	r := Rules{Home: home}
	in := func(kv ...any) map[string]any {
		m := map[string]any{}
		for i := 0; i+1 < len(kv); i += 2 {
			m[kv[i].(string)] = kv[i+1]
		}
		return m
	}
	rem := []string{"ls", "make test"}
	for _, c := range []struct {
		name, tool string
		input      map[string]any
		folder     string
		want       Verdict
	}{
		// reads inside home or the chat folder go ahead
		{"read in home", "read", in("path", home+"/notes.txt"), home, Allow},
		{"read relative in folder", "read", in("path", "w.txt"), work, Allow},
		{"read ~/", "read", in("path", "~/notes.txt"), work, Allow},
		{"read @-prefixed", "read", in("path", "@"+home+"/notes.txt"), work, Allow},
		{"read file:// in home", "read", in("path", "file://"+home+"/notes.txt"), work, Allow},
		{"read via link inside home", "read", in("path", home+"/proj-link/a.go"), work, Allow},
		{"ls default = folder", "ls", in(), work, Allow},
		{"grep default with a regex ..", "grep", in("pattern", "a..b"), home + "/proj/sub", Allow},
		{"find in home", "find", in("pattern", "*.go", "path", "~/proj/sub"), work, Allow},
		{"grep in a folder with no sensitive names", "grep", in("pattern", "x", "path", "~/proj/sub"), work, Allow},
		{"ls ~/proj (names only; .env.local is a name)", "ls", in("path", "~/proj/app"), work, Allow},
		{"read ~/.pi/agent/settings.json (not auth*)", "read", in("path", "~/.pi/agent/settings.json"), work, Allow},
		// sensitive places inside home ask
		{"read ~/.ssh key", "read", in("path", "~/.ssh/id_ed25519"), home, Ask},
		{"ls ~/.ssh", "ls", in("path", "~/.ssh"), home, Ask},
		{"read pi auth", "read", in("path", home+"/.pi/agent/auth.json"), home, Ask},
		{"read gh hosts", "read", in("path", "~/.config/gh/hosts.yml"), home, Ask},
		{"read through a link to ~/.ssh", "read", in("path", "~/proj/keys/id_ed25519"), home, Ask},
		{"read a link to authorized_keys", "read", in("path", "~/proj/ak"), home, Ask},
		{"read .env.* anywhere", "read", in("path", "~/proj/app/.env.local"), home, Ask},
		{"grep rooted at home (rg --hidden)", "grep", in("pattern", "x", "path", "~"), work, Ask},
		{"grep default in home folder", "grep", in("pattern", "x"), home, Ask},
		{"find rooted at ~/.pi", "find", in("pattern", "*", "path", "~/.pi"), work, Ask},
		{"ls ~ (above ~/.ssh)", "ls", in("path", "~"), work, Ask},
		{"grep a folder holding a .env file", "grep", in("pattern", "x", "path", "~/proj"), work, Ask},
		// reads elsewhere ask
		{"read /etc", "read", in("path", "/etc/hostname"), home, Ask},
		{"read ~/../x", "read", in("path", "~/../x"), work, Ask},
		{"read relative ../ out of folder", "read", in("path", "../outside/secret"), work, Ask},
		{"read symlink in home → /etc", "read", in("path", home+"/etc-link/hostname"), home, Ask},
		{"read symlink in home → outside", "read", in("path", "~/out-link/secret"), work, Ask},
		{"link then .. (pi cleans first: home/x; walked: outside/..)", "read", in("path", home+"/out-link/../notes.txt"), work, Ask},
		{"outside link into home then ..", "read", in("path", outside+"/into-home/../../notes.txt"), work, Ask},
		{"missing file asks", "read", in("path", home+"/nope.txt"), home, Ask},
		{"read with no path", "read", in(), home, Ask},
		{"path not a string", "ls", in("path", 3), home, Ask},
		{"~user isn't expanded (relative, missing)", "read", in("path", "~root/x"), home, Ask},
		{"remote file URL", "read", in("path", "file://host"+home+"/notes.txt"), home, Ask},
		{"find pattern climbs", "find", in("pattern", "../../*"), home, Ask},
		{"grep glob climbs", "grep", in("pattern", "x", "glob", "../*"), home, Ask},
		{"chat folder / doesn't count", "read", in("path", "/etc/hostname"), "/", Ask},
		// commands, writes, edits, other tools ask
		{"bash", "bash", in("command", "echo hi"), home, Ask},
		{"remembered exact", "bash", in("command", "ls"), home, Allow},
		{"remembered + trailing space", "bash", in("command", "ls "), home, Ask},
		{"remembered + ; other", "bash", in("command", "ls; rm x"), home, Ask},
		{"remembered prefix", "bash", in("command", "make test && curl x"), home, Ask},
		{"empty command not remembered", "bash", in("command", ""), home, Ask},
		{"write in home", "write", in("path", home+"/n.txt", "content", "x"), home, Ask},
		{"edit in home", "edit", in("path", home+"/notes.txt"), home, Ask},
		{"extension tool", "web_fetch", in("url", "https://x"), home, Ask},
		{"mcp tool", "mcp__x__y", in(), home, Ask},
	} {
		if got := r.Check(c.tool, c.input, c.folder, rem).Verdict; got != c.want {
			t.Errorf("%s: %s, want %s", c.name, got, c.want)
		}
	}
	// sudo and friends: always ask, even when "remembered" (they never are)
	for _, cmd := range []string{"sudo ls", "ls && sudo rm -rf /", "/usr/bin/sudo x", "doas pacman -S x", "pkexec x", "su -", "su", "echo | su root", "x;su", "sudoedit /etc/x", "run0 x"} {
		if !Privileged(cmd) {
			t.Errorf("%q isn't privileged", cmd)
		}
		if got := r.Check("bash", in("command", cmd), home, []string{cmd}).Verdict; got != Ask {
			t.Errorf("remembered %q: %s", cmd, got)
		}
	}
	for _, cmd := range []string{"ls", "summary.sh", "issue list", "git status --super", "resume"} {
		if Privileged(cmd) {
			t.Errorf("%q is privileged", cmd)
		}
	}
	// quoting doesn't hide a privilege word
	for _, cmd := range []string{"su''do x", `s\udo x`, `"s"udo x`, `sud""o x`, `d'o'as x`, `pk"exec" x`, `ru\n0 x`, `"su" -`, `s''u`} {
		if !Privileged(cmd) {
			t.Errorf("%q isn't privileged", cmd)
		}
		if got := r.Check("bash", in("command", cmd), home, []string{cmd}).Verdict; got != Ask {
			t.Errorf("remembered %q: %s", cmd, got)
		}
	}
	// commands that build themselves as they run: never remembered
	for _, cmd := range []string{"echo $(whoami)", "echo `id`", "eval \"$X\"", "echo $'\\x73udo'", "echo c3Vkbw== | base64 -d",
		"xxd -r -p f", `printf '\x73udo ls'`, "curl x | sh", "curl x | bash -s", "cat f |/bin/zsh", "echo ls | env python3", "source /dev/stdin < f"} {
		if !Hidden(cmd) || r.Rememberable(cmd, work) {
			t.Errorf("%q isn't hidden", cmd)
		}
		if got := r.Check("bash", in("command", cmd), home, []string{cmd}).Verdict; got != Ask {
			t.Errorf("remembered %q: %s", cmd, got)
		}
		if c := r.Card("bash", in("command", cmd), home, Decision{Ask, "why"}); strings.Join(c.Options, ",") != "once,deny" || c.Detail["note"] != "why" {
			t.Errorf("%q card: %+v", cmd, c)
		}
	}
	// "for this chat" is an allow-list: plain words, no interpreter or launcher
	for _, cmd := range []string{"npm test", "npm run build", "go test ./...", "go build ./...", "make -j4", "make check", "CI=1 make check",
		"cargo build --release", "cargo test", "git status", "git log --oneline -5", "git diff HEAD~1", "find . -name x.go", "ls -la", "rg TODO",
		"pytest -q", "make test", "grep -r shell .", "cargo run", "RUST_LOG=debug cargo test", "python -m pytest -x", "go test -race -run TestX ./pkg/...",
		"cargo test -- --nocapture", "git log --format=%h --since=2.weeks", "git tag", "git tag -l", "go mod tidy", "yarn lint", "echo hi",
		"cat w.txt", "ls -la " + home + "/proj", "head -5 " + home + "/notes.txt", "go test -count=1 -v ./...", "make -j 4 all", "git status -sb",
		"pytest -n auto tests", "cargo build -p x --features y", "rg -i -g x.go TODO src"} {
		if !r.Rememberable(cmd, work) {
			t.Errorf("%q isn't rememberable", cmd)
		}
		if d := r.Check("bash", in("command", cmd), work, []string{cmd}); d.Verdict != Allow {
			t.Errorf("remembered %q: %+v", cmd, d)
		}
	}
	for _, cmd := range []string{"echo id |& bash", "echo id | env sh", "echo id | command bash", "echo id | xargs sh -c", "bash <(rev f)",
		"bash -c id", "sh -c id", "bash <<< id", "sh <<EOF\nid\nEOF", "find . -exec sh -c id ;", "find . -exec id", "env -S id", "python -c id",
		"python3 -c x", "perl -e x", "node -e x", "awk 'BEGIN{system(x)}'", "awk -f x", "bash <(rev <<< 'di odus')",
		`perl -e 'system(reverse "di odus")'`, `python -c "import os;os.system(chr(115)+'udo id')"`, "echo odus | rev | xargs -I% % id",
		"X=s; ${X}udo id", "printf -v c 'sud%s' o; $c id", "echo $HOME", "git log --oneline | head", "printf 'hi'", "timeout 5 make",
		"nice make", "watch ls", "nohup x", "/bin/bash x", "X=1 bash x", "sed -n 1p f", "git -c core.pager=sh log", "ls > f", "ls *",
		"cd ~ && ls", "ls\nrm x", "X=1", "eval x", "exec ls", "ssh-add -l", "uv run pytest", "tar -xzf a.tgz", "ssh-keygen -l -f k.pub",
		// round 3
		"LD_PRELOAD=/tmp/x.so ls", "PATH=/tmp make", "GIT_SSH_COMMAND=x git fetch", "PAGER=sh git log", "EDITOR=x git commit",
		"GOFLAGS=-toolexec=x go test", "NODE_OPTIONS=--require=x npm test", "RUSTFLAGS=x cargo build", "CC=x make", "PYTHONPATH=x pytest",
		"/tmp/x", "./x.sh", "../bin/sh", "FOO=1 ./a", "CI=1 ./a", "bin/tool",
		"npx cowsay", "bunx x", "uvx ruff", "pnpx x", "npm exec x", "npm x y", "pnpm dlx x", "pnpm exec x", "yarn dlx x", "pipx run x", "uv tool run x",
		"git -c x=y status", "git -p log", "git --paginate log", "git fetch --upload-pack=x", "git push --receive-pack=x", "git diff --ext-diff",
		"git log --output=f", "git --exec-path=/tmp status", "ssh -o ProxyCommand=x host", "ssh -oProxyCommand=x h", "ssh -o x h",
		"rsync -e x a b", "rsync --rsh=x a b", "scp -S x a b", "tar --to-command=x -xf a", "tar --checkpoint-action=exec=x -cf a b",
		"tar --use-compress-program=x -xf a", "tar -I x -xf a", "tar -Ix -xf a", "x --exec=y", "x -command y", "sftp -o x h",
		"docker run x", "podman run x", "kubectl exec x", "vi f", "view f", "ex f", "ed f", "less f", "more f", "man ls", "nano f", "emacs f",
		// round 4
		"npm -y exec foo", "pnpm -C x dlx foo", "rsync -avze x a b", "scp -Sx a b", "tar -xIf x a", "git -C /tmp/x status",
		"git --git-dir=/tmp/x status", "git --work-tree=/tmp status", "make -C /tmp/x", "make -f /tmp/x", "make -Cx", "make --file=x",
		"make SHELL=x", "make MAKEFLAGS=x", "make X=Y", "make -e", "make --eval=x", "cargo --manifest-path /tmp/x build",
		"cargo build --manifest-path=/tmp/x", "cargo -Z x build", "cargo build --config x", "cargo -C /tmp build", "go test -exec x ./...",
		"go test -exec=x", "go build -toolexec x", "go vet -vettool=x", "go build -overlay x", "go build -modfile x", "go build -C /tmp",
		"go build -o /tmp/x", "go env -w X=1", "go install x@latest", "go run x@latest", "go mod edit -replace x", "go generate",
		"pytest -p x", "pytest -c x", "pytest -o x=y", "pytest --rootdir=/tmp", "python -m pytest -p x", "xdg-open f", "at now", "tmux",
		"nix run x", "git rebase -x id", "rg --pre x y", "rg --pre=x y", "rg -z y", "npm install foo", "npm i foo", "npm run", "npm --prefix /tmp test",
		"npm test --script-shell=x", "bun test --preload x", "bun -r x test", "git branch -D x", "git branch -d x", "git branch -m x",
		"git branch --delete x", "git tag v1", "git tag -d v1", "git commit -m x", "git push", "git checkout x", "git grep -O x",
		"git log --ext-diff", "git show --output=x", "cat ~/.ssh/id", "find . -delete", "find . -fprint f", "find . -execdir x",
		"date -s 1", "tree -o f", "file -C -m x", "cargo install x", "cargo +nightly build", "yarn add x", "bun x foo", "npm run -x",
		// round 5: options are an allow-list; paths
		"make --dir /tmp/x", "make --fi x", "make --makef x", "make --dir=x", "go build --o x", "go env --w GOFLAGS=-toolexec=/tmp/x", "go env -w X=1",
		"go env", "go run ./cmd/x", "go run x.go", "bun run /tmp/x.ts", "pytest /tmp/test_x.py", "go run /tmp/x.go", "pytest --basetemp=x",
		"pytest --basetemp x", "tree -ao f", "go test -coverprofile=x ./...", "go test -cpuprofile x", "go test -memprofile=x", "go test -trace x",
		"go test -outputdir x", "cargo build --target-dir /x", "cargo build --target-dir x", "git branch -f x", "git branch --delete-merged",
		"git branch --edit-desc", "git branch x", "LANG=../../tmp/x ls", "LANG=x/y ls", "cat /etc/passwd", "cat " + home + "/.ssh/id_ed25519",
		"ls " + home + "/.ssh", "ls " + home, "cat ../outside/secret", "grep -r x " + home, "go test ../...", "make ../x", "npm test --prefix x",
		"npm test -- x", "go mod tidy -go=1.21", "git log -p", "git diff --output=x", "git log --exec x", "cargo clippy -- -C linker=x",
		"cargo build -Z x", "rg --hidden x", "rg --pre=x y", "find . -fls x", "find / -name x", "head -c 5 /etc/shadow",
		// round 6 (controller): value smuggling, bun run, recursive grep without a path, "=" after --, jq env
		"make --jobs -f/tmp/mk", "make --jobs -C/x", "bun run uname", "bun run npx x", "bun run dev", "grep -r hunter2", "grep -rl BEGIN",
		"grep -R -e KEY", "cargo test -- --logfile=/home/u/.bashrc", "cargo run -- --out=/etc/x", "jq -n env", "jq . w.txt"} {
		if r.Rememberable(cmd, work) {
			t.Errorf("%q is rememberable", cmd)
		}
		if d := r.Check("bash", in("command", cmd), work, []string{cmd}); d.Verdict != Ask {
			t.Errorf("remembered %q: %+v", cmd, d)
		}
		if c := r.Card("bash", in("command", cmd), work, Decision{Ask, "why"}); slices.Contains(c.Options, "chat") {
			t.Errorf("%q card offers chat", cmd)
		}
	}
	// ai.sensitivePaths replaces the default list
	r2 := Rules{Home: home, Sensitive: func() []string { return []string{"~/proj/sub"} }}
	if got := r2.Check("read", in("path", "~/.ssh/id_ed25519"), home, nil).Verdict; got != Allow {
		t.Errorf("custom list: ~/.ssh %s", got)
	}
	if d := r2.Check("read", in("path", "~/proj/sub"), home, nil); d.Verdict != Ask || !strings.Contains(d.Reason, "touches ~/proj/sub") {
		t.Errorf("custom list: %+v", d)
	}
	_ = outside
}

func TestCards(t *testing.T) {
	home, work, _ := layout(t)
	ask := Decision{Ask, "why"}
	c := Rules{Home: home}.Card("bash", map[string]any{"command": "echo hi\nls -la"}, work, ask)
	if strings.Join(c.Options, ",") != "once,deny" || c.Detail["note"] != "why" {
		t.Errorf("multi-line card: %+v", c)
	}
	c = Rules{Home: home}.Card("bash", map[string]any{"command": "ls -la"}, work, ask)
	if c.Detail["command"] != "ls -la" || c.Detail["cwd"] != work || c.Detail["kind"] != "command" || strings.Join(c.Options, ",") != "once,chat,deny" {
		t.Errorf("bash card: %+v", c)
	}
	if c.Detail["note"] != nil {
		t.Errorf("plain command has a note: %v", c.Detail["note"])
	}
	c = Rules{Home: home}.Card("bash", map[string]any{"command": "sudo ls"}, work, ask)
	if strings.Join(c.Options, ",") != "once,deny" || c.Detail["note"] != "why" {
		t.Errorf("sudo card: %+v", c)
	}
	c = Rules{Home: home}.Card("edit", map[string]any{"path": "a.go", "edits": []any{map[string]any{"oldText": "a\nb", "newText": "c"}, map[string]any{"oldText": "x", "newText": "y"}}}, work, ask)
	want := "@@ change 1 of 2\n- a\n- b\n+ c\n\n@@ change 2 of 2\n- x\n+ y"
	if c.Detail["diff"] != want || c.Detail["path"] != "a.go" || strings.Join(c.Options, ",") != "once,deny" {
		t.Errorf("edit card: %q", c.Detail["diff"])
	}
	long := strings.Repeat("line\n", 5000)
	c = Rules{Home: home}.Card("write", map[string]any{"path": "/x/y", "content": long}, work, ask)
	if c.Detail["content"] != long || c.Detail["kind"] != "write" {
		t.Error("write card cut the content")
	}
	c = Rules{Home: home}.Card("read", map[string]any{"path": "~/etc-link/hostname"}, work, ask)
	if c.Detail["path"] != "~/etc-link/hostname" || c.Detail["kind"] != "read" || c.Detail["tool"] != "read" {
		t.Errorf("read card: %+v", c.Detail)
	}
	if real, _ := c.Detail["real"].(string); real != "" && !strings.HasPrefix(real, "/etc") {
		t.Errorf("real: %v", c.Detail["real"])
	}
	// writes and edits say where they really land
	c = Rules{Home: home}.Card("write", map[string]any{"path": "~/proj/ak", "content": "k"}, work, ask)
	if c.Detail["cwd"] != work || c.Detail["real"] != home+"/.ssh/authorized_keys" || !strings.Contains(c.Detail["note"].(string), "leads somewhere else") || !strings.Contains(c.Detail["note"].(string), "touches ~/.ssh") {
		t.Errorf("write through a link: %+v", c.Detail)
	}
	c = Rules{Home: home}.Card("write", map[string]any{"path": "new/dir/f.txt", "content": "k"}, home+"/proj", ask)
	if c.Detail["real"] != nil || c.Detail["note"] != nil {
		t.Errorf("plain new file: %+v", c.Detail)
	}
	c = Rules{Home: home}.Card("write", map[string]any{"path": "~/out-link/new/f", "content": "k"}, work, ask)
	if c.Detail["real"] != filepath.Dir(work)+"/outside/new/f" || !strings.Contains(c.Detail["note"].(string), "outside your home") {
		t.Errorf("new file through a link: %+v", c.Detail)
	}
	c = Rules{Home: home}.Card("edit", map[string]any{"path": "/etc/hosts", "edits": []any{map[string]any{"oldText": "a", "newText": "b"}}}, work, ask)
	if c.Detail["cwd"] != work || !strings.Contains(c.Detail["note"].(string), "outside your home") {
		t.Errorf("edit outside: %+v", c.Detail)
	}
	c = Rules{Home: home}.Card("read", map[string]any{"path": "~/proj/keys/id_ed25519"}, work, ask)
	if c.Detail["private"] != "~/.ssh" {
		t.Errorf("private read: %+v", c.Detail)
	}
	c = Rules{Home: home}.Card("web_fetch", map[string]any{"url": "https://x"}, work, ask)
	if c.Detail["kind"] != "tool" || !strings.Contains(c.Detail["text"].(string), `"url": "https://x"`) || strings.Join(c.Options, ",") != "once,deny" {
		t.Errorf("tool card: %+v", c)
	}
	// nothing displayable → deny only
	for _, x := range []struct {
		tool  string
		input map[string]any
	}{{"bash", map[string]any{}}, {"bash", map[string]any{"command": "  "}}, {"mystery", map[string]any{}}, {"edit", map[string]any{}}} {
		c = Rules{Home: home}.Card(x.tool, x.input, work, ask)
		if strings.Join(c.Options, ",") != "deny" {
			t.Errorf("%s %v: options %v", x.tool, x.input, c.Options)
		}
	}
	// a bash call without a command has nothing to run: deny only, whatever else it sent
	c = Rules{Home: home}.Card("bash", map[string]any{"command": "", "timeout": 3.0}, work, ask)
	if strings.Join(c.Options, ",") != "deny" {
		t.Errorf("odd bash: %+v", c)
	}
}

type rec struct {
	mu  sync.Mutex
	evs []ai.Event
}

func (r *rec) emit(e ai.Event) { r.mu.Lock(); r.evs = append(r.evs, e); r.mu.Unlock() }
func (r *rec) approval(t *testing.T) ai.Approval {
	t.Helper()
	for i := 0; i < 200; i++ {
		r.mu.Lock()
		for _, e := range r.evs {
			if e.Kind == ai.KindApproval {
				a := e.Data.(ai.Approval)
				r.evs = nil
				r.mu.Unlock()
				return a
			}
		}
		r.mu.Unlock()
		time.Sleep(5 * time.Millisecond)
	}
	t.Fatal("no approval")
	return ai.Approval{}
}

func TestApprovalsRequestAnswer(t *testing.T) {
	home, _, _ := layout(t)
	r := &rec{}
	p := &Approvals{Rules: Rules{Home: home}, Emit: r.emit}
	ctx := context.Background()
	type res struct {
		ok     bool
		reason string
	}
	ask := func(cmd string) chan res {
		ch := make(chan res, 1)
		go func() {
			ok, why := p.Request(ctx, "c1", "bash", map[string]any{"command": cmd}, home)
			ch <- res{ok, why}
		}()
		return ch
	}
	// a read in home: no card
	if ok, _ := p.Request(ctx, "c1", "read", map[string]any{"path": home + "/notes.txt"}, home); !ok {
		t.Fatal("read in home asked")
	}
	// once
	ch := ask("echo hi")
	a := r.approval(t)
	if err := p.Answer("c2", a.ID, "once", ""); err == nil {
		t.Error("another chat answered")
	}
	p.Answer("c1", a.ID, "once", "")
	if got := <-ch; !got.ok {
		t.Error("once didn't allow")
	}
	// deny with a note
	ch = ask("rm -rf x")
	a = r.approval(t)
	p.Answer("c1", a.ID, "deny", "not that one")
	if got := <-ch; got.ok || got.reason != "The user denied this in AnoShell: not that one" {
		t.Errorf("deny: %+v", got)
	}
	// chat: remembered byte-exact for this chat only
	ch = ask("make test")
	a = r.approval(t)
	p.Answer("c1", a.ID, "chat", "")
	<-ch
	if ok, _ := p.Request(ctx, "c1", "bash", map[string]any{"command": "make test"}, home); !ok {
		t.Error("remembered command asked again")
	}
	for _, cmd := range []string{"make test ", "make test; rm x", "make  test"} {
		ch = ask(cmd)
		a = r.approval(t)
		p.Answer("c1", a.ID, "deny", "")
		<-ch
	}
	other := make(chan bool, 1)
	go func() {
		ok, _ := p.Request(ctx, "c2", "bash", map[string]any{"command": "make test"}, home)
		other <- ok
	}()
	a = r.approval(t)
	p.Answer("c2", a.ID, "deny", "")
	if <-other {
		t.Error("remembered in another chat")
	}
	// sudo: chat isn't offered, an attempt is refused, and it asks again next time
	ch = ask("sudo make install")
	a = r.approval(t)
	if strings.Join(a.Options, ",") != "once,deny" {
		t.Errorf("sudo options %v", a.Options)
	}
	if err := p.Answer("c1", a.ID, "chat", ""); err == nil {
		t.Error("chat accepted for sudo")
	}
	p.Answer("c1", a.ID, "once", "")
	<-ch
	ch = ask("sudo make install")
	a = r.approval(t)
	p.Answer("c1", a.ID, "deny", "")
	<-ch
	// Forget (chat closed): asks again
	p.Forget("c1")
	ch = ask("make test")
	a = r.approval(t)
	p.Answer("c1", a.ID, "deny", "")
	<-ch
	// ctx ends (turn stopped, 10-min detach stopping it, agent gone): denied, card withdrawn
	cctx, cancel := context.WithCancel(ctx)
	ch2 := make(chan bool, 1)
	go func() {
		ok, _ := p.Request(cctx, "c1", "write", map[string]any{"path": "x", "content": "y"}, home)
		ch2 <- ok
	}()
	a = r.approval(t)
	cancel()
	if <-ch2 {
		t.Error("allowed after the turn ended")
	}
	r.mu.Lock()
	var done bool
	for _, e := range r.evs {
		if d, ok := e.Data.(ai.ApprovalDone); ok && e.Kind == ai.KindApprovalDone && d.ID == a.ID && d.Answer == "" {
			done = true
		}
	}
	r.mu.Unlock()
	if !done {
		t.Error("withdrawn card has no approval_done")
	}
	if err := p.Answer("c1", a.ID, "once", ""); err == nil {
		t.Error("answered a withdrawn card")
	}
}

// Behind the security wall a command card also offers "outside": answered
// with Outside, never remembered; other cards and the safety net never offer it.
func TestApprovalsOutside(t *testing.T) {
	home, _, _ := layout(t)
	r := &rec{}
	p := &Approvals{Rules: Rules{Home: home}, Emit: r.emit}
	ctx := context.Background()
	ask := func(tool string, input map[string]any, outside bool) chan Outcome {
		ch := make(chan Outcome, 1)
		go func() {
			o, _, _ := p.Ask(ctx, "c1", tool, input, home, outside)
			ch <- o
		}()
		return ch
	}
	cmd := map[string]any{"command": "make test"}
	ch := ask("bash", cmd, true)
	a := r.approval(t)
	if strings.Join(a.Options, ",") != "once,chat,deny,outside" {
		t.Errorf("wall command options %v", a.Options)
	}
	p.Answer("c1", a.ID, "outside", "")
	if o := <-ch; o != Outside {
		t.Errorf("outside answered %d", o)
	}
	ch = ask("bash", cmd, true) // not remembered
	a = r.approval(t)
	p.Answer("c1", a.ID, "once", "")
	if o := <-ch; o != Allowed {
		t.Errorf("once answered %d", o)
	}
	ch = ask("bash", map[string]any{"command": "sudo ls"}, true)
	a = r.approval(t)
	if strings.Join(a.Options, ",") != "once,deny,outside" {
		t.Errorf("sudo wall options %v", a.Options)
	}
	p.Answer("c1", a.ID, "deny", "")
	<-ch
	ch = ask("write", map[string]any{"path": "x", "content": "y"}, true)
	a = r.approval(t)
	if slices.Contains(a.Options, "outside") {
		t.Errorf("a write card offers outside: %v", a.Options)
	}
	if err := p.Answer("c1", a.ID, "outside", ""); err == nil {
		t.Error("outside accepted on a write card")
	}
	p.Answer("c1", a.ID, "deny", "")
	<-ch
	go p.Request(ctx, "c1", "bash", cmd, home) // the safety net: never offered
	a = r.approval(t)
	if slices.Contains(a.Options, "outside") {
		t.Errorf("safety net offers outside: %v", a.Options)
	}
	if err := p.Answer("c1", a.ID, "outside", ""); err == nil {
		t.Error("outside accepted on a safety-net card")
	}
	p.Answer("c1", a.ID, "deny", "")
}

// Answering one of two pending cards leaves the chat waiting (not working)
// until the last one is answered.
func TestApprovalsStateWithTwoCards(t *testing.T) {
	home, _, _ := layout(t)
	r := &rec{}
	p := &Approvals{Rules: Rules{Home: home}, Emit: r.emit}
	done := make(chan bool, 2)
	ask := func(cmd string) ai.Approval {
		go func() {
			ok, _ := p.Request(context.Background(), "c1", "bash", map[string]any{"command": cmd}, home)
			done <- ok
		}()
		return r.approval(t)
	}
	lastState := func() any {
		r.mu.Lock()
		defer r.mu.Unlock()
		var s any
		for _, e := range r.evs {
			if e.Kind == ai.KindState {
				s = e.Data
			}
		}
		return s
	}
	a1, a2 := ask("echo 1"), ask("echo 2")
	r.mu.Lock()
	r.evs = nil
	r.mu.Unlock()
	p.Answer("c1", a1.ID, "once", "")
	<-done
	if s := lastState(); s != ai.StateWaiting {
		t.Errorf("one card still pending: state %v", s)
	}
	p.Answer("c1", a2.ID, "once", "")
	<-done
	if s := lastState(); s != ai.StateWorking {
		t.Errorf("all answered: state %v", s)
	}
}
