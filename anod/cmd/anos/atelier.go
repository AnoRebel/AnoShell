package main

import (
	"bufio"
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"time"

	"ano/anod/internal/atelier"
	"ano/anod/internal/config"
	"ano/anod/internal/ipc"
)

const atelierUsage = `usage: anos atelier [themes|looks|pieces|plugins|lockscreens|powermenus|desktop-themes|launcher-faces|wallpapers|rices]   open Settings on the Atelier
       anos atelier list [type] [--json]
       anos atelier refresh
       anos atelier install <type> <id> [--catalog URL] [--yes]
       anos atelier remove <type> <id>
       anos atelier wallhaven [query…] [--page N] [--purity sfw|sketchy|nsfw] [--sorting S] [--json]
       anos atelier wallhaven-install <id>
       anos atelier pack <dir|file> [--type T] [--id ID] [--version V] [--url-base URL] [--out DIR]`

func atelierCmd(args []string) int {
	if len(args) == 0 || isAtelierType(args[0]) {
		tab := ""
		if len(args) > 0 {
			tab = args[0]
		}
		return atelierOpen(tab)
	}
	sock := ipc.DefaultSocketPath()
	fail := func(err error) int {
		fmt.Fprintln(os.Stderr, "anos atelier:", err)
		return 1
	}
	switch args[0] {
	case "list", "refresh":
		fs := flag.NewFlagSet("atelier "+args[0], flag.ExitOnError)
		asJSON := fs.Bool("json", false, "machine-readable output")
		fs.Parse(args[1:])
		req := map[string]any{"type": fs.Arg(0)}
		raw, err := ipc.CallTimeout(sock, "atelier."+args[0], req, 2*time.Minute)
		if err != nil {
			return fail(err)
		}
		if *asJSON {
			fmt.Println(string(raw))
			return 0
		}
		var res atelier.ListResult
		json.Unmarshal(raw, &res)
		for _, c := range res.Catalogs {
			state := "ok"
			if c.Offline {
				state = "offline (cached): " + c.Error
			} else if !c.OK {
				state = c.Error
			}
			fmt.Printf("catalog  %s  %s\n", c.Name, state)
		}
		for _, it := range res.Items {
			extra := ""
			if it.Update != "" {
				extra += "  update " + it.Update
			}
			if it.Modified {
				extra += "  modified"
			}
			if it.Revoked {
				extra += "  REVOKED"
			}
			fmt.Printf("%-10s %-24s %-9s %s%s\n", it.Type, it.ID, it.Source, it.Version, extra)
		}
		for _, c := range res.Catalog {
			state := "available"
			if c.Installed {
				state = "installed"
			}
			if c.Unavailable != "" {
				state = c.Unavailable
			}
			fmt.Printf("%-10s %-24s %-9s %s  %s (%s)\n", c.Type, c.ID, "catalog", c.Version, state, c.CatalogName)
		}
		return 0
	case "install":
		fs := flag.NewFlagSet("atelier install", flag.ExitOnError)
		catalog := fs.String("catalog", "", "the catalog URL (default: the first that lists it)")
		yes := fs.Bool("yes", false, "install code content without asking")
		pos := parseInterleaved(fs, args[1:])
		if len(pos) != 2 {
			fmt.Fprintln(os.Stderr, atelierUsage)
			return 2
		}
		raw, err := ipc.CallTimeout(sock, "atelier.prepare", map[string]any{"type": pos[0], "id": pos[1], "catalog": *catalog}, 3*time.Minute)
		if err != nil {
			return fail(err)
		}
		var p atelier.Prepared
		json.Unmarshal(raw, &p)
		cancel := func() { ipc.Call(sock, "atelier.cancel", map[string]any{"token": p.Token}) }
		fmt.Printf("%s %s by %s, from %s\n", p.Name, p.Version, orDash(p.Author), p.CatalogName)
		if len(p.Changes) > 0 {
			fmt.Printf("What's new in %s:\n", p.Version)
			for _, l := range p.Changes {
				fmt.Printf("  • %s\n", l)
			}
		}
		if len(p.ModifiedFiles) > 0 {
			fmt.Printf("You changed these files since installing; the update replaces them: %s\n", strings.Join(p.ModifiedFiles, ", "))
		}
		ask := len(p.ModifiedFiles) > 0
		if p.Code || p.CapabilitiesChanged {
			ask = true
			fmt.Println("This item contains code that runs with your shell's rights, unsandboxed.")
			fmt.Println("Catalog review is not a security audit.")
			fmt.Printf("Declared hosts: %s\nDeclared commands: %s\n", orDash(strings.Join(p.Hosts, ", ")), orDash(strings.Join(p.Commands, ", ")))
			if p.CapabilitiesChanged {
				fmt.Println("Its declared hosts or commands changed since the installed version.")
			}
			if len(p.Findings) == 0 {
				fmt.Println("Static audit: no findings.")
			}
			for _, f := range p.Findings {
				fmt.Printf("  [%s] %s  %s:%d  %s\n", f.Severity, f.Rule, f.File, f.Line, f.Detail)
			}
		}
		if ask && !*yes && !confirm("Install? [y/N] ") {
			cancel()
			fmt.Println("Nothing installed.")
			return 1
		}
		raw, err = ipc.CallTimeout(sock, "atelier.commit", map[string]any{"token": p.Token}, time.Minute)
		if err != nil {
			cancel()
			return fail(err)
		}
		var c struct{ Path string }
		json.Unmarshal(raw, &c)
		fmt.Println("Installed:", c.Path)
		return 0
	case "remove":
		if len(args) != 3 {
			fmt.Fprintln(os.Stderr, atelierUsage)
			return 2
		}
		if _, err := ipc.Call(sock, "atelier.remove", map[string]any{"type": args[1], "id": args[2]}); err != nil {
			return fail(err)
		}
		fmt.Println("Removed.")
		return 0
	case "pack":
		fs := flag.NewFlagSet("atelier pack", flag.ExitOnError)
		var o atelier.PackOptions
		fs.StringVar(&o.Type, "type", "", "content type (default: from the manifest)")
		fs.StringVar(&o.ID, "id", "", "item id (default: from the manifest or folder name)")
		fs.StringVar(&o.Version, "version", "", "version (default: from the manifest)")
		fs.StringVar(&o.URLBase, "url-base", "", "https URL of the folder the archive will be published in")
		fs.StringVar(&o.OutDir, "out", ".", "folder for the archive")
		pos := parseInterleaved(fs, args[1:])
		if len(pos) != 1 {
			fmt.Fprintln(os.Stderr, atelierUsage)
			return 2
		}
		out, e, err := atelier.Pack(pos[0], o)
		if err != nil {
			return fail(err)
		}
		fmt.Fprintln(os.Stderr, "wrote", out)
		if o.URLBase == "" {
			fmt.Fprintln(os.Stderr, "no --url-base: fill in the entry's url (https) before publishing")
		}
		b, _ := json.MarshalIndent(e, "", "  ")
		fmt.Println(string(b))
		return 0
	case "wallhaven":
		fs := flag.NewFlagSet("atelier wallhaven", flag.ExitOnError)
		var q atelier.WallhavenQuery
		fs.IntVar(&q.Page, "page", 1, "result page")
		fs.StringVar(&q.Purity, "purity", "", "sfw (default), sketchy or nsfw (needs your API key)")
		fs.StringVar(&q.Sorting, "sorting", "", "date_added, relevance, random, views, favorites or toplist")
		asJSON := fs.Bool("json", false, "machine-readable output")
		q.Query = strings.Join(parseInterleaved(fs, args[1:]), " ")
		raw, err := ipc.CallTimeout(sock, "atelier.wallhaven", q, time.Minute)
		if err != nil {
			return fail(err)
		}
		if *asJSON {
			fmt.Println(string(raw))
			return 0
		}
		var res atelier.WallhavenResult
		json.Unmarshal(raw, &res)
		if res.Error != "" {
			return fail(errors.New(res.Error))
		}
		for _, w := range res.Items {
			mark := ""
			if w.Installed {
				mark = "  installed"
			}
			fmt.Printf("%-8s %-10s %5d KiB  %s%s\n", w.ID, w.Resolution, w.FileSize>>10, w.URL, mark)
		}
		fmt.Printf("page %d of %d\n", res.Page, res.LastPage)
		return 0
	case "wallhaven-install":
		if len(args) != 2 {
			fmt.Fprintln(os.Stderr, atelierUsage)
			return 2
		}
		raw, err := ipc.CallTimeout(sock, "atelier.wallhavenInstall", map[string]any{"id": args[1]}, 3*time.Minute)
		if err != nil {
			return fail(err)
		}
		var c struct{ Path string }
		json.Unmarshal(raw, &c)
		fmt.Println("Installed:", c.Path)
		return 0
	case "help", "-h", "--help":
		fmt.Println(atelierUsage)
		return 0
	}
	fmt.Fprintln(os.Stderr, atelierUsage)
	return 2
}

func isAtelierType(s string) bool {
	for _, t := range atelier.Types {
		if s == t {
			return true
		}
	}
	return false
}

// atelierOpen shows the Atelier page: through the running shell, else standalone Settings.
func atelierOpen(tab string) int {
	args := []string{"atelier", "open"}
	if tab != "" {
		args = append(args, tab)
	}
	if _, err := shellCall(args...); err == nil {
		return 0
	}
	c := exec.Command("qs", "-n", "-p", filepath.Join(config.ShellDir(), "settings.qml"))
	c.Env = append(os.Environ(), "ANO_SETTINGS_PAGE=atelier", "ANO_ATELIER_TAB="+tab)
	c.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	if err := c.Start(); err != nil {
		fmt.Fprintln(os.Stderr, "anos atelier:", err)
		return 1
	}
	c.Process.Release()
	return 0
}

// parseInterleaved lets flags follow positional arguments.
func parseInterleaved(fs *flag.FlagSet, args []string) []string {
	var pos []string
	for {
		fs.Parse(args)
		args = fs.Args()
		if len(args) == 0 {
			return pos
		}
		pos, args = append(pos, args[0]), args[1:]
	}
}

func confirm(prompt string) bool {
	fmt.Print(prompt)
	line, _ := bufio.NewReader(os.Stdin).ReadString('\n')
	a := strings.ToLower(strings.TrimSpace(line))
	return a == "y" || a == "yes"
}

func orDash(s string) string {
	if s == "" {
		return "—"
	}
	return s
}
