pragma Singleton
pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import qs.modules.common.functions
import "ConfigDelta.js" as ConfigDelta
import "../lock/lockLayout.js" as LockLayout

Singleton {
    id: root
    property string filePath: Directories.shellConfigPath
    property string userOverridePath: Directories.userConfigPath
    property alias options: configOptionsJsonAdapter
    property bool ready: false
    property int readWriteDelay: 50 // milliseconds

    // The user's per-machine delta. Sparse JS object — only keys the user
    // has actually changed live here. Writes from setNestedValue land
    // here, then get serialized to userOverridePath. The bundled config
    // is never written to.
    property var _userDelta: ({})
    // Set by BarStyle (services can't be imported here): applies the pill/dock
    // edge swap rule for edges set over IPC.
    property var edgeMover: null
    // Bumped whenever the user delta changes, so origin bindings re-evaluate.
    property int deltaRevision: 0
    // Keys whose user value came from a legacy-key migration.
    property var _migratedKeys: ({})

    // Where a key's effective value comes from: "user" (your config file),
    // "migrated" (moved there from an old key) or "default" (bundled).
    function originOf(nestedKey) {
        void root.deltaRevision
        if (root._migratedKeys[nestedKey]) return "migrated"
        const [parent, leaf] = root._walkPath(root._userDelta, nestedKey, false)
        return (parent !== null && parent !== undefined && leaf in parent) ? "user" : "default"
    }
    // Changes since the last write, replayed onto the file when it changed on
    // disk meanwhile (ConfigDelta.applyOps), so neither side is lost.
    property var _pendingOps: []
    // The user file's text as last read or written: a reload that finds the
    // same text is our own write's echo (or nothing new) and is skipped.
    property string _diskText: ""
    // The file changed on disk and the reload hasn't landed: writing now
    // would overwrite that edit, so the reload merges and writes instead.
    property bool _diskStale: false
    // A bundle (re)load resets the adapter, so the next user load applies even
    // when the user file is unchanged.
    property bool _forceUserApply: false

    // Walk a dot-path on `obj`, creating empty objects as needed for
    // intermediate segments. Returns [parent, leafKey] so the caller can
    // assign or delete the leaf.
    function _walkPath(obj, dotPath, createMissing) {
        const keys = dotPath.split(".");
        let cur = obj;
        for (let i = 0; i < keys.length - 1; ++i) {
            if (cur[keys[i]] === undefined || cur[keys[i]] === null
                || typeof cur[keys[i]] !== "object" || root._isArrayLike(cur[keys[i]])) {
                if (!createMissing) return [null, null];
                cur[keys[i]] = {};
            }
            cur = cur[keys[i]];
        }
        return [cur, keys[keys.length - 1]];
    }

    // The `var` property (a plain JS object, not a JsonObject) a dot-path goes
    // into, if any: { holder, key, rest }, holder[key] being that property and
    // rest the path inside it. null when the path ends on a declared property.
    function _varHolder(dotPath) {
        const keys = dotPath.split(".");
        let cur = root.options;
        for (let i = 0; i < keys.length - 1; ++i) {
            const next = cur?.[keys[i]];
            if (!next || typeof next !== "object" || root._isArrayLike(next)) return null;
            if (typeof next.objectName !== "string") return { holder: cur, key: keys[i], rest: keys.slice(i + 1).join(".") };
            cur = next;
        }
        return null;
    }

    // Whether a dot-path names a key the schema declares. Assigning an
    // undeclared property on a JsonAdapter/JsonObject throws, which would
    // stop a write or a preview halfway; below a `var` property (a plain JS
    // object) any key is allowed.
    property var _warnedUndeclared: ({})
    function isDeclared(dotPath) {
        let cur = root.options
        for (const k of dotPath.split(".")) {
            if (cur === null || cur === undefined || typeof cur !== "object") return true
            if (typeof cur.objectNameChanged !== "function") return true // plain object: free-form
            if (!(k in cur)) return false
            cur = cur[k]
        }
        return true
    }
    function _undeclared(dotPath) {
        if (root.isDeclared(dotPath)) return false
        if (!root._warnedUndeclared[dotPath]) {
            root._warnedUndeclared[dotPath] = true
            console.warn(`[Config] ${dotPath} is not a setting; skipped`)
        }
        return true
    }

    // Arrays read from a JsonAdapter list property are V4Sequence wrappers,
    // which Array.isArray rejects.
    function _isArrayLike(v) {
        return Array.isArray(v) || Object.prototype.toString.call(v) === "[object V4Sequence]"
    }

    // Walk keys inside an array/object value, stepping into arrays by index
    // and creating missing objects. Returns [parent, leafKey].
    function _walkArrayPath(obj, keys) {
        let cur = obj;
        for (let i = 0; i < keys.length - 1; ++i) {
            const k = Array.isArray(cur) ? Number(keys[i]) : keys[i];
            if (cur[k] === undefined || cur[k] === null || typeof cur[k] !== "object") cur[k] = {};
            cur = cur[k];
        }
        const last = keys[keys.length - 1];
        return [cur, Array.isArray(cur) ? Number(last) : last];
    }

    // Set nested config value by dot-path (e.g., "bar.position").
    // Writes both to live in-memory state (so UI updates immediately) AND
    // to the user delta (so the change persists to ~/.config/anoshell/config.json).
    function setNestedValue(nestedKey, value) {
        // Auto-convert string booleans/numbers — keeps existing call sites working
        let convertedValue = value;
        if (typeof value === "string") {
            const trimmed = value.trim();
            if (trimmed === "true" || trimmed === "false" || !isNaN(Number(trimmed))) {
                try { convertedValue = JSON.parse(trimmed); } catch (e) { convertedValue = value; }
            }
        }

        // Paths into a top-level array (bars.0.groups) are copy-on-write: the
        // whole array is cloned, changed and assigned back, live and in the
        // delta. Assigning is what notifies bindings (reading a JsonAdapter
        // array gives a copy, so changing it in place is lost), and storing
        // the whole array keeps the delta an array, not {"0": …}.
        const keys = nestedKey.split(".");
        if (keys.length > 1 && root._isArrayLike(root.options[keys[0]])) {
            const arr = Array.from(JSON.parse(JSON.stringify(root.options[keys[0]])));
            const [p, leaf] = root._walkArrayPath(arr, keys.slice(1));
            if (JSON.stringify(p[leaf]) === JSON.stringify(convertedValue)) return;
            if (root.recordUndo)
                root._pushUndo({ key: nestedKey, mine: keys[0] in root._userDelta, old: p[leaf] === undefined ? null : JSON.parse(JSON.stringify(p[leaf])) });
            p[leaf] = convertedValue;
            root.options[keys[0]] = arr;
            root._userDelta[keys[0]] = JSON.parse(JSON.stringify(arr));
            root._pendingOps = root._pendingOps.concat([{ key: keys[0], value: arr }]);
            userDeltaWriteTimer.restart();
            return;
        }

        if (root._undeclared(nestedKey)) return;

        // 1. Live in-memory mutation — UI sees the change this tick. A key
        // inside a `var` property (a plain JS object) is changed on a copy
        // that's assigned back: changed in place, nothing bound to it updates.
        const vh = root._varHolder(nestedKey);
        const liveCopy = vh ? root._deepClone(vh.holder[vh.key]) : null;
        const [liveParent, liveLeaf] = vh ? root._walkPath(liveCopy, vh.rest, true) : root._walkPath(root.options, nestedKey, true);
        if (root.recordUndo && JSON.stringify(liveParent[liveLeaf]) !== JSON.stringify(convertedValue))
            root._pushUndo({ key: nestedKey, mine: root.originOf(nestedKey) === "user", old: liveParent[liveLeaf] === undefined ? null : JSON.parse(JSON.stringify(liveParent[liveLeaf])) });
        // No-op when nothing changes. Controls echo their initial value
        // through onValueChanged/onCheckedChanged at creation; without this
        // every such echo was persisted into the user delta (defaults written
        // into an untouched config on first start).
        if (JSON.stringify(liveParent[liveLeaf]) === JSON.stringify(convertedValue)) return;
        liveParent[liveLeaf] = convertedValue;
        if (vh) vh.holder[vh.key] = liveCopy;

        // 2. User delta mutation — persists to disk
        const [deltaParent, deltaLeaf] = root._walkPath(root._userDelta, nestedKey, true);
        deltaParent[deltaLeaf] = convertedValue;
        root._pendingOps = root._pendingOps.concat([{ key: nestedKey, value: convertedValue }]);

        userDeltaWriteTimer.restart();
    }

    // ── Undo (in-place Customize) ─────────────────────────────────────────
    // While recordUndo is on, every change pushes { key, old }; undo() puts
    // the last one back (written like any change).
    property bool recordUndo: false
    property var undoStack: []
    // The last 50 changes are kept.
    function _pushUndo(entry) { root.undoStack = root.undoStack.concat([entry]).slice(-50) }
    // Settings and Customize both record while open (a count, so one closing
    // doesn't stop the other).
    property int _undoHolders: 0
    function holdUndo(on) { root._undoHolders = Math.max(0, root._undoHolders + (on ? 1 : -1)); root.recordUndo = root._undoHolders > 0 }
    function undo() {
        if (root.undoStack.length === 0) return ""
        const last = root.undoStack[root.undoStack.length - 1]
        root.undoStack = root.undoStack.slice(0, -1)
        const was = root.recordUndo
        root.recordUndo = false
        // A key that was at its default goes back to the default (out of
        // your config file), not to a written copy of it.
        const top = last.key.split(".")[0]
        if (last.mine) root.setNestedValue(last.key, last.old)
        else root.resetToDefault(root._isArrayLike(root.options[top]) ? top : last.key)
        root.recordUndo = was
        return last.key
    }

    // ── Preview (presets) ─────────────────────────────────────────────────
    // preview({ "bar.style": "classic", … }) shows values live without
    // writing anything; cancelPreview() puts the previous ones back,
    // commitPreview() keeps them (written like any Settings change).
    property var _previewOld: null      // key → value before the preview
    property var _previewNew: null
    readonly property bool previewing: _previewOld !== null
    // A preview over a running one changes only the keys that differ, so an unchanged
    // value (a desktop theme) isn't torn down and rebuilt by a pick elsewhere.
    function preview(values) {
        const arrayKey = k => k.includes(".") && root._isArrayLike(root.options[k.split(".")[0]])
        // Dropping an array path: its snapshot is the whole array, so start over.
        if (root._previewNew !== null && Object.keys(root._previewNew).some(k => !(k in values) && arrayKey(k))) root.cancelPreview()
        const prev = root._previewNew ?? {}
        const old = root._previewOld ?? {}
        for (const k of Object.keys(prev)) {
            if (k in values || !(k in old)) continue
            const [p, leaf] = root._walkPath(root.options, k, true)
            p[leaf] = old[k]
            delete old[k]
        }
        for (const k of Object.keys(values)) {
            if (k in prev && JSON.stringify(prev[k]) === JSON.stringify(values[k])) continue
            const keys = k.split(".")
            if (keys.length > 1 && root._isArrayLike(root.options[keys[0]])) {
                // Arrays (bars.0.edge): change a copy and assign it whole, as setNestedValue does.
                const top = "\u0000" + keys[0]
                if (!(top in old)) old[top] = JSON.parse(JSON.stringify(root.options[keys[0]]))
                const arr = Array.from(JSON.parse(JSON.stringify(root.options[keys[0]])))
                const [p, leaf] = root._walkArrayPath(arr, keys.slice(1))
                p[leaf] = values[k]
                root.options[keys[0]] = arr
                continue
            }
            if (root._undeclared(k)) continue
            const [p, leaf] = root._walkPath(root.options, k, true)
            if (!(k in old)) old[k] = p[leaf] === undefined ? null : JSON.parse(JSON.stringify(p[leaf]))
            p[leaf] = values[k]
        }
        root._previewOld = old
        root._previewNew = values
    }
    function cancelPreview() {
        if (root._previewOld === null) return
        for (const k of Object.keys(root._previewOld)) {
            if (k.startsWith("\u0000")) { root.options[k.slice(1)] = root._previewOld[k]; continue }
            const [p, leaf] = root._walkPath(root.options, k, true)
            p[leaf] = root._previewOld[k]
        }
        root._previewOld = null
        root._previewNew = null
    }
    function commitPreview() {
        if (root._previewOld === null) return
        const vals = root._previewNew
        root.cancelPreview() // back to the stored values, so setNestedValue sees a change
        for (const k of Object.keys(vals)) root.setNestedValue(k, vals[k])
    }
    // The user's settings as a preset: every key they changed (dotted), minus
    // anything that looks like a credential (keys live in secrets/, but be sure).
    function exportValues() {
        const out = {}
        const walk = (obj, prefix) => {
            for (const k of Object.keys(obj)) {
                const path = prefix ? `${prefix}.${k}` : k
                const v = obj[k]
                if (/key|token|secret|password|passwd|cookie/i.test(k)) continue
                if (v && typeof v === "object" && !Array.isArray(v)) walk(v, path)
                else out[path] = v
            }
        }
        walk(root._userDelta, "")
        return out
    }

    // True when at least one key has been overridden by the user.
    readonly property bool hasUserOverrides: {
        // Re-evaluate when _userDelta changes (deletes in place only bump
        // deltaRevision, at the write).
        void root.deltaRevision;
        const d = root._userDelta;
        if (!d) return false;
        for (const _ in d) return true;
        return false;
    }

    // True when any of the given top-level config keys is in the user
    // delta. Used by per-page Settings headers to show/hide their reset
    // affordance based on whether that page has any overridden values.
    function hasOverridesForRoots(roots) {
        void root.deltaRevision; // a binding calling this re-runs on every write
        const d = root._userDelta;
        if (!d || !roots) return false;
        for (const r of roots) // a dotted root ("updates.channel") is one key inside its parent
            if (r.includes(".") ? root.originOf(r) === "user" : d[r] !== undefined) return true;
        return false;
    }

    // Wipe the entire user delta and restore every value to the bundle
    // default. Triggers one disk write; the user file becomes "{}\n".
    function resetAllToDefaults() {
        root._userDelta = {};
        root._pendingOps = root._pendingOps.concat([{ all: true }]);
        root._migratedKeys = {};
        // Back to the bundled defaults from the snapshot (re-reading an
        // unchanged bundle doesn't reset the adapter), and save now.
        root._restoreDefaults();
        userDeltaWriteTimer.stop();
        root._writeUserDelta();
    }

    // Reset multiple dot-paths (or top-level keys) in one shot. Useful
    // for "Reset this page" buttons in the Settings UI — pass the page's
    // configRoots and every key under those subtrees clears.
    function resetPaths(paths) {
        if (!paths || paths.length === 0) return;
        let touched = false;
        for (const p of paths) {
            if (typeof p !== "string" || p.length === 0) continue;
            if (p.includes(".")) { root.resetToDefault(p); continue; }
            // Top-level: drop the whole subtree and put its bundled default
            // back live (from the snapshot, not by re-reading the bundle).
            if (root._userDelta[p] !== undefined) {
                delete root._userDelta[p];
                root._pendingOps = root._pendingOps.concat([{ key: p, reset: true }]);
                touched = true;
            }
            for (const k of Object.keys(root._migratedKeys))
                if (k === p || k.startsWith(p + ".")) delete root._migratedKeys[k];
            if (root._bundleDefaults[p] !== undefined)
                root._deepMergeInto(root.options, { [p]: root._deepClone(root._bundleDefaults[p]) });
        }
        if (touched) {
            userDeltaWriteTimer.stop();
            root._writeUserDelta();
        }
    }

    // Reset a dot-path to its bundled default. Removes the key from the
    // user delta and restores the in-memory value from the freshly-loaded
    // bundle defaults. Empty intermediate objects in the delta are
    // pruned so the file stays tidy.
    function resetToDefault(nestedKey) {
        if (root.recordUndo && root.originOf(nestedKey) === "user") {
            const [lp, ll] = root._walkPath(root.options, nestedKey, false)
            if (lp !== null && lp !== undefined && lp[ll] !== undefined)
                root._pushUndo({ key: nestedKey, mine: true, old: JSON.parse(JSON.stringify(lp[ll])) })
        }
        delete root._migratedKeys[nestedKey];
        // Remove from delta and prune empty parents
        const segments = nestedKey.split(".");
        const trail = [root._userDelta];
        for (let i = 0; i < segments.length - 1; ++i) {
            const next = trail[trail.length - 1][segments[i]];
            if (!next || typeof next !== "object") return; // not in delta
            trail.push(next);
        }
        delete trail[trail.length - 1][segments[segments.length - 1]];
        root._pendingOps = root._pendingOps.concat([{ key: nestedKey, reset: true }]);
        for (let i = trail.length - 1; i > 0; --i) {
            if (Object.keys(trail[i]).length === 0) {
                delete trail[i - 1][segments[i - 1]];
            } else {
                break;
            }
        }

        // Restore live value from bundle defaults
        const [bundleParent, bundleLeaf] = root._walkPath(root._bundleDefaults, nestedKey, false);
        if (bundleParent !== null && bundleLeaf in bundleParent) {
            const [liveParent, liveLeaf] = root._walkPath(root.options, nestedKey, true);
            liveParent[liveLeaf] = bundleParent[bundleLeaf];
        }

        userDeltaWriteTimer.restart();
    }

    // Bundled-defaults snapshot — parsed once on bundle load, used by
    // resetToDefault to restore values without re-reading the file.
    property var _bundleDefaults: ({})

    // Recursively merge `override` into `target`. Plain objects are merged;
    // arrays and scalars replace target's value.
    // A key the schema doesn't have (typo, old or newer key) or a value of the
    // wrong type is skipped with a warning; before, the throw aborted the merge
    // and every later user setting was silently lost. `anos config validate`
    // lists such keys.
    function _deepMergeInto(target, override, prefix) {
        if (!override || typeof override !== "object" || Array.isArray(override))
            return;
        for (const key in override) {
            const value = override[key];
            const path = prefix ? `${prefix}.${key}` : key;
            const isPlainObject = value && typeof value === "object" && !Array.isArray(value);
            if (isPlainObject && root._isArrayLike(target[key]) && Object.keys(value).every(k => /^\d+$/.test(k))) {
                // Older deltas saved array edits as {"0": {…}}: merge per index.
                const arr = JSON.parse(JSON.stringify(target[key]));
                for (const k in value) {
                    const i = Number(k);
                    if (arr[i] && typeof arr[i] === "object" && value[k] && typeof value[k] === "object") root._deepMergeInto(arr[i], value[k], `${path}.${k}`);
                    else arr[i] = value[k];
                }
                target[key] = arr;
            } else if (isPlainObject && target[key] && typeof target[key] === "object" && !root._isArrayLike(target[key])) {
                if (typeof target[key].objectName === "string") {
                    root._deepMergeInto(target[key], value, path); // a JsonObject: its own properties notify
                } else {
                    // A `var` property's object: merged into a copy that's assigned back when it differs,
                    // so what's bound to it updates (changed in place, nothing would).
                    const copy = root._deepClone(target[key]);
                    root._deepMergeInto(copy, value, path);
                    if (JSON.stringify(copy) !== JSON.stringify(target[key])) target[key] = copy;
                }
            } else {
                try {
                    target[key] = value;
                } catch (e) {
                    console.warn(`[Config] ignoring ${path}: ${e.message ?? e}`);
                }
            }
        }
    }

    // Deep-clone a plain JS structure. Used to snapshot the bundle so the
    // adapter's live mutations don't leak back into our defaults.
    function _deepClone(obj) {
        if (obj === null || obj === undefined) return obj;
        if (typeof obj !== "object") return obj;
        if (Array.isArray(obj)) return obj.map(v => root._deepClone(v));
        const out = {};
        for (const k in obj) out[k] = root._deepClone(obj[k]);
        return out;
    }

    // Snapshot the JsonAdapter's current state into a plain JS object.
    // Used to capture bundled defaults right after bundle load (before the
    // user delta is merged in).
    function _snapshotAdapter(adapter) {
        const out = {};
        for (const key in adapter) {
            // Skip QML internals / signals / functions
            if (key.startsWith("_") || key.startsWith("on")) continue;
            const v = adapter[key];
            if (typeof v === "function") continue;
            if (v && typeof v === "object" && typeof v.objectName === "string") {
                // Nested JsonObject
                out[key] = root._snapshotAdapter(v);
            } else {
                out[key] = root._deepClone(v);
            }
        }
        return out;
    }

    // Fire a desktop notification about a config error. Critical urgency
    // so the user sees it even if DND is on. App name "Ano Shell" so it's
    // grouped with other shell-originated notifications.
    function _notifyConfigError(summary, body) {
        Quickshell.execDetached([
            "notify-send",
            "-u", "critical",
            "-a", "Ano Shell",
            "-i", "dialog-error",
            summary,
            body
        ]);
    }

    // Pull a human-readable position string out of a SyntaxError. JS engines
    // report line/column inconsistently — try to find any of the common
    // patterns and fall back to the raw message.
    function _formatJsonErrorLocation(rawMessage, text) {
        const m = String(rawMessage || "");
        // Pattern: "at line 5 column 12" or "line 5 column 12"
        const lineCol = m.match(/line\s+(\d+)\s+column\s+(\d+)/i);
        if (lineCol) return `line ${lineCol[1]}, column ${lineCol[2]}`;
        // Pattern: "at position 42"
        const pos = m.match(/position\s+(\d+)/i);
        if (pos) {
            const idx = parseInt(pos[1], 10);
            const before = text.slice(0, idx);
            const line = before.split("\n").length;
            const lastNl = before.lastIndexOf("\n");
            const col = lastNl < 0 ? idx + 1 : idx - lastNl;
            return `line ${line}, column ${col}`;
        }
        return null;
    }

    function _loadUserDelta() {
        const text = (userOverrideFileView.text() || "").trim();
        if (text.length === 0) {
            root._userDelta = {};
            return;
        }
        try {
            const parsed = JSON.parse(text);
            if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
                const msg = `${root.userOverridePath} must contain a JSON object (got ${Array.isArray(parsed) ? "array" : typeof parsed}). Last-known config kept.`;
                console.warn(`[Config] ${msg}`);
                root._notifyConfigError("Config error", msg);
                // Don't clobber _userDelta — keep the last good state in memory
                return;
            }
            root._userDelta = parsed;
            root.deltaRevision++;
        } catch (e) {
            const where = root._formatJsonErrorLocation(e.message, text);
            const detail = where ? `${e.message} (${where})` : e.message;
            const msg = `Could not parse ${root.userOverridePath}: ${detail}. Last-known config kept.`;
            console.warn(`[Config] ${msg}`);
            root._notifyConfigError("Config parse error", msg);
            // Keep prior _userDelta — better than nuking the user's settings
            // because of a stray comma
        }
    }

    // options = bundled defaults + your delta, rebuilt from the defaults
    // snapshot so a key you removed from the file goes back to its default.
    // Defaults with your changes on top, applied in one pass: each setting goes straight to its final value. (Restoring
    // every default first and then your changes flipped every changed setting through its default, so an outside edit
    // of the file unloaded and reloaded each module switched on in it.)
    function _applyUserDelta() {
        if (!root._bundleSnapped) {
            root._deepMergeInto(root.options, root._userDelta);
            return;
        }
        const merged = root._deepClone(root._bundleDefaults);
        root._deepMergeInto(merged, root._userDelta);
        root._deepMergeInto(root.options, merged);
    }
    function _restoreDefaults() {
        if (root._bundleSnapped) root._deepMergeInto(root.options, root._deepClone(root._bundleDefaults));
    }

    property bool _bundleSnapped: false
    property string _bundleText: ""

    function _writeUserDelta() {
        root.deltaRevision++;
        // An outside edit is still being read: its onLoaded merges the
        // pending changes into it and writes then.
        if (root._diskStale) return;
        const text = JSON.stringify(root._userDelta, null, 2) + "\n";
        root._pendingOps = [];
        if (text === root._diskText) return; // nothing changed
        root._diskText = text;
        userOverrideFileView.setText(text);
    }

    // Called from the user file's onLoaded / onLoadFailed with what is on disk.
    function _userFileLoaded(text) {
        root._diskStale = false;
        if (!root._bundleSnapped) return; // the bundle's load reloads this file
        if (text === root._diskText && !root._forceUserApply) {
            if (root._pendingOps.length) userDeltaWriteTimer.restart();
            return;
        }
        root._forceUserApply = false;
        root._diskText = text;
        const pending = root._pendingOps;
        root._loadUserDelta();
        if (pending.length) root._userDelta = ConfigDelta.applyOps(root._userDelta, pending);
        root._applyUserDelta();
        root._migrateLegacyKeys();
        root.ready = true;
        if (pending.length) userDeltaWriteTimer.restart();
    }

    Timer {
        id: bundleReloadTimer
        interval: root.readWriteDelay
        repeat: false
        onTriggered: configFileView.reload()
    }

    // Debounced write of the user delta. Multiple setNestedValue calls
    // within readWriteDelay coalesce into one disk write.
    Timer {
        id: userDeltaWriteTimer
        interval: root.readWriteDelay
        repeat: false
        onTriggered: root._writeUserDelta()
    }

    Timer {
        id: userReloadTimer
        interval: root.readWriteDelay
        repeat: false
        onTriggered: userOverrideFileView.reload()
    }

    // One-shot migration of legacy config keys.
    // Idempotent: only acts when a legacy key is present. Migrated keys
    // land in the user delta (since the bundle is now read-only).
    function _migrateLegacyKeys() {
        const opts = root.options;
        if (!opts) return;
        let migrated = false;

        // activSpot -> anoSpot (module rename)
        if (opts.activSpot && !opts.anoSpot) {
            // Copy into delta so the migration persists
            root._userDelta.anoSpot = root._deepClone(opts.activSpot);
            opts.anoSpot = opts.activSpot;
            migrated = true;
        }
        if (opts.activSpot) {
            // Can't actually delete from the bundled JsonAdapter — that
            // would write back. The legacy key stays harmlessly in the
            // bundle; the new key wins on read.
        }

        // bar.weather.enableGPS and nightLight.latitude/longitude moved to
        // location (mode auto, or manual coordinates).
        const wBlock = root._userDelta?.bar?.weather;
        if (wBlock && wBlock.enableGPS !== undefined) { delete wBlock.enableGPS; migrated = true; }
        const nlOld = root._userDelta?.nightLight;
        if (nlOld && (nlOld.latitude !== undefined || nlOld.longitude !== undefined)) {
            if ((nlOld.latitude || nlOld.longitude) && root._userDelta?.location?.mode === undefined) {
                root._userDelta.location = Object.assign(root._userDelta.location ?? {}, { mode: "manual", latitude: nlOld.latitude ?? 0, longitude: nlOld.longitude ?? 0 });
                opts.location.mode = "manual"; opts.location.latitude = nlOld.latitude ?? 0; opts.location.longitude = nlOld.longitude ?? 0;
                root._migratedKeys["location.mode"] = true;
            }
            delete nlOld.latitude; delete nlOld.longitude;
            migrated = true;
        }

        // nightLight.mode "schedule" (enable + sun times) -> nightLight.schedule "sun";
        // enable is now the "warm now" toggle.
        const nlBlock = root._userDelta?.nightLight;
        if (nlBlock && nlBlock.mode !== undefined) {
            if (nlBlock.mode === "schedule" && nlBlock.schedule === undefined) {
                nlBlock.schedule = "sun";
                nlBlock.enable = false;
                opts.nightLight.schedule = "sun";
                opts.nightLight.enable = false;
                root._migratedKeys["nightLight.schedule"] = true;
            }
            delete nlBlock.mode;
            migrated = true;
        }

        // hud.enabled -> hud.enable (the HUD always read `enable`).
        const hudBlock = root._userDelta?.hud;
        if (hudBlock && hudBlock.enabled !== undefined) {
            if (hudBlock.enable === undefined) hudBlock.enable = hudBlock.enabled;
            root._migratedKeys["hud.enable"] = true;
            delete hudBlock.enabled;
            opts.hud.enable = hudBlock.enable;
            migrated = true;
        }

        // appearance.theme.static -> appearance.theme.name. The previous
        // property name `static` is a QML reserved word and broke shell
        // load; rename for the schema, migrate any user-delta value over.
        const themeBlock = root._userDelta?.appearance?.theme;
        if (themeBlock && typeof themeBlock === "object") {
            // The migrated leaf may be the literal "static" key in JS-object
            // form because the file was edited externally before the rename.
            if (typeof themeBlock["static"] === "string"
                && themeBlock["static"].length > 0
                && (!themeBlock.name || themeBlock.name.length === 0)) {
                themeBlock.name = themeBlock["static"];
                delete themeBlock["static"];
                migrated = true;
            } else if (themeBlock["static"] !== undefined) {
                // Stale empty value — drop it.
                delete themeBlock["static"];
                migrated = true;
            }
        }

        // lock.enable -> lock.locker; the built-in lock's lock.layout -> lock.layouts.default.
        const lockBlock = root._userDelta?.lock;
        if (lockBlock && lockBlock.enable !== undefined) {
            // Off meant "another locker handles it" and the shell's lock bind did nothing: keep it that way.
            if (lockBlock.enable === false && lockBlock.locker === undefined) {
                lockBlock.locker = "external";
                opts.lock.locker = "external";
                if (lockBlock.externalCommand === undefined) { lockBlock.externalCommand = ""; opts.lock.externalCommand = ""; }
            }
            delete lockBlock.enable;
            migrated = true;
        }
        if (lockBlock && lockBlock.layout !== undefined) {
            const els = LockLayout.migrate(lockBlock.layout);
            if (els && !lockBlock.layouts?.default) {
                lockBlock.layouts = Object.assign({}, lockBlock.layouts ?? {}, { default: els });
                opts.lock.layouts = root._deepClone(lockBlock.layouts);
            }
            delete lockBlock.layout;
            migrated = true;
        }

        // anoSpot.autoHide was a switch: true is "always", false "off".
        const spotBlock = root._userDelta?.anoSpot;
        if (spotBlock && typeof spotBlock.autoHide === "boolean") {
            spotBlock.autoHide = spotBlock.autoHide ? "always" : "off";
            opts.anoSpot.autoHide = spotBlock.autoHide;
            root._migratedKeys["anoSpot.autoHide"] = true;
            migrated = true;
        }

        // bar.autoHide.enable (a switch) -> bar.autoHide.mode; bars[].autoHide
        // true/false -> "always"/"off" on that bar (as anos config migrate).
        const barHide = root._userDelta?.bar?.autoHide;
        if (barHide && barHide.enable !== undefined) {
            if (barHide.mode === undefined && typeof barHide.enable === "boolean") {
                barHide.mode = barHide.enable ? "always" : "off";
                opts.bar.autoHide.mode = barHide.mode;
                root._migratedKeys["bar.autoHide.mode"] = true;
            }
            delete barHide.enable;
            migrated = true;
        }
        const barList = root._userDelta?.bars;
        if (Array.isArray(barList) && barList.some(b => typeof b?.autoHide === "boolean")) {
            barList.forEach(b => { if (typeof b?.autoHide === "boolean") b.autoHide = b.autoHide ? "always" : "off" });
            opts.bars = root._deepClone(barList);
            migrated = true;
        }

        if (migrated) userDeltaWriteTimer.restart();
    }

    FileView {
        id: configFileView
        path: root.filePath
        watchChanges: true
        // Bundle is read-only — settings UI writes to the user delta.
        // Setting blockWrites prevents the adapter from echoing changes
        // back into the file we just loaded from.
        blockWrites: true
        onFileChanged: bundleReloadTimer.restart()
        onLoaded: {
            // Bundle reload resets the adapter to bundle defaults. We
            // re-snapshot the defaults (in case the bundle itself changed,
            // e.g. shell upgrade), then request a user-delta reload —
            // the actual apply (and legacy-key migration) happens in
            // userOverrideFileView.onLoaded, after _userDelta is populated.
            // Snapshot the defaults only when the bundle itself changed (a
            // shell upgrade): re-reading an unchanged file leaves the adapter
            // as it was — merged with your delta — so a re-snapshot then
            // would take your settings for the defaults.
            const bundleText = configFileView.text();
            if (!root._bundleSnapped || bundleText !== root._bundleText) {
                root._bundleDefaults = root._snapshotAdapter(configOptionsJsonAdapter);
                root._bundleText = bundleText;
                root._bundleSnapped = true;
            }
            root._forceUserApply = true;
            userOverrideFileView.reload();
            // ready flips after the delta has been applied (in user-file
            // onLoaded / onLoadFailed handlers).
        }
        onLoadFailed: error => {
            if (error == FileViewError.FileNotFound) {
                console.warn(`[Config] bundled config not found at ${root.filePath} — using built-in defaults`);
                if (!root._bundleSnapped) {
                    root._bundleDefaults = root._snapshotAdapter(configOptionsJsonAdapter);
                    root._bundleSnapped = true;
                }
                root._forceUserApply = true;
                userOverrideFileView.reload();
            }
        }

        JsonAdapter {
            id: configOptionsJsonAdapter

            // ═══════════════════════════════════════════════════════════════
            // Panel Families
            // ═══════════════════════════════════════════════════════════════
            property string panelFamily: "ano" // "ano" default, extensible
            // Dynamic module loading — list of panel IDs to activate.
            // Populated by family defaults on first run. Empty array means
            // "all modules enabled" (see ModulesConfig for the convention).
            property var enabledPanels: []
            // Modules switched off in Settings → Modules (empty = none). Supersedes
            // enabledPanels, which is only read for configs that still have it.
            property var disabledPanels: []
            property bool familyTransitionAnimation: true
            // A short hello when `anos start|restart` brings the shell up, and a goodbye when `anos stop|restart` ends it.
            property bool greeter: true

            // ═══════════════════════════════════════════════════════════════
            // Compositor
            // ═══════════════════════════════════════════════════════════════
            property JsonObject compositor: JsonObject {
                // "auto" = detect from the session environment; otherwise force a
                // backend: "hyprland" | "niri" | "sway" | "mango" | "labwc" | "umbriel" | "generic"
                // (sway, mango, labwc and umbriel are experimental).
                property string backend: "auto"
            }

            // ═══════════════════════════════════════════════════════════════
            // Display & Bezel
            // ═══════════════════════════════════════════════════════════════
            property JsonObject display: JsonObject {
                property string primaryMonitor: "" // empty = auto (focused screen)
            }

            // ═══════════════════════════════════════════════════════════════
            // Appearance
            // ═══════════════════════════════════════════════════════════════
            property JsonObject appearance: JsonObject {
                // Look (looks/*.json or ~/.config/anoshell/looks/): "" follows the
                // panel family's default; familyLooks sets one per family.
                property string look: ""
                property var familyLooks: ({})
                // The look's surface texture (caustics, grain, grid, clay light).
                property bool lookTextures: true
                // Corner radius. enable false: square corners everywhere (pills
                // and round switches stay round). scale multiplies the look's
                // radii. levels: one surface kind's outer corner in px, -1 =
                // follow the global value. windows is the compositor's own window
                // rounding (anod writes it to the managed file).
                property JsonObject radius: JsonObject {
                    property bool enable: true
                    property real scale: 1
                    property JsonObject levels: JsonObject {
                        property real windows: -1
                        property real panels: -1
                        property real popups: -1
                        property real widgets: -1
                        property real bar: -1
                        property real dock: -1
                    }
                }
                // Outline of every shell surface (Appearance.borders); a look's
                // thicker stroke wins. Connected: one outline around the frame.
                property JsonObject border: JsonObject {
                    property bool enable: true
                    property real width: 1
                }
                // Glass material on panels and cards, with any look: a tint over
                // the compositor's blur, wallpaper refraction at the edges and an
                // edge light. The tint thickens over bright wallpaper for contrast.
                property JsonObject glass: JsonObject {
                    property bool enable: false
                    property real tint: 0.55
                    property real edgeLight: 0.6
                    property real refraction: 0.5
                }
                property int bezel: 0 // Global gap from screen edges (px) for ALL elements
                property bool extraBackgroundTint: true

                // Defaults use free/libre, widely-available families so a fresh
                // install renders correctly without proprietary fonts. Geist
                // (OFL, Vercel) for UI; JetBrainsMono Nerd Font for mono/icons
                // (the exact installed family name is "JetBrainsMono NF", NOT
                // "JetBrains Mono NF"). Users can override per-machine in
                // ~/.config/anoshell/config.json (e.g. Google Sans).
                property JsonObject fonts: JsonObject {
                    property string main: "Geist"
                    property string numbers: "Geist"
                    property string title: "Geist"
                    property string iconNerd: "JetBrainsMono NF"
                    property string monospace: "JetBrainsMono NF"
                    property string reading: "Readex Pro"
                    property string expressive: "Geist"
                    // Every text size (0.6–1.8).
                    property real scale: 1
                    // A family per surface kind; "" follows main.
                    property JsonObject levels: JsonObject {
                        property string bar: ""
                        property string panels: ""
                        property string popups: ""
                        property string widgets: ""
                        property string dock: ""
                    }
                }

                // Connected shell mode: one SDF pass draws the rounded screen
                // frame with the bar/sidebars/popouts fused into it by concave
                // junction arcs, so the shell reads as a single surface. Opt-in;
                // when disabled every surface draws its own floating background.
                property JsonObject connectedCorners: JsonObject {
                    property bool enable: false
                    // Screen-corner rounding.
                    property real radius: 18
                    // Width of the painted frame band on each screen edge. This is
                    // the visible bezel the desktop sits inside. It must be > 0 for
                    // the frame's elevation shadow to have somewhere to fall —
                    // at 0 the shadow would bleed inward over your windows, so it
                    // is suppressed entirely.
                    property real thickness: 7
                    // Drop the compositor's OUTER gap while connected mode is on,
                    // so windows sit flush against the painted frame instead of
                    // being inset by a second, unpainted gap. Inner gaps (between
                    // windows) are left alone.
                    property bool manageGaps: true
                    // The outer gap to restore when connected mode turns off (or
                    // manageGaps is disabled). Should match the compositor config's
                    // floating-mode gaps_out.
                    property int floatingGapsOut: 5
                    // Opacity of the painted frame surface. Below 1.0 the frame
                    // becomes translucent; pair with `blur` so what shows through is
                    // the blurred desktop rather than a raw see-through panel.
                    property real opacity: 1.0
                    // Ask the compositor to blur behind the frame surface. Only has
                    // a visible effect when opacity < 1.0 (a fully opaque frame has
                    // nothing to see through to).
                    property bool blur: false
                    // Jelly: a surface growing out of the frame gives at its
                    // free edge and springs back (Ryoku-style). jellyAmount
                    // scales the give (0–3).
                    property bool jelly: false
                    property real jellyAmount: 1.0
                }

                // Material 3 elevation shadows (SDF shader). Default off — when
                // disabled the shader zeroes both shadow terms and the padding
                // collapses, so it costs nearly nothing.
                property JsonObject shadows: JsonObject {
                    property bool enable: false
                    property real intensity: 1.0   // scales blur radius
                    property real opacity: 1.0     // scales shadow alpha
                }

                property JsonObject transparency: JsonObject {
                    property bool enable: true
                    // Automatic (wallpaper-vibrancy) mode pushed background up to
                    // ~0.22 and content to 0.9, which made surfaces unreadable.
                    // Use fixed, modest values — a subtle see-through that reads
                    // well over the compositor blur, with fully opaque content.
                    property bool automatic: false
                    property real backgroundTransparency: 0.08
                    property real contentTransparency: 0.0
                }

                property JsonObject colors: JsonObject {
                    property bool darkMode: true
                    // Material You variant matugen generates (anod): tonal-spot, content,
                    // expressive, fidelity, fruit-salad, monochrome, neutral, rainbow, vibrant.
                    property string schemeType: "tonal-spot"
                    // Which of the wallpaper's colours seeds the palette (matugen --prefer):
                    // saturation, less-saturation, darkness, lightness, value.
                    property string prefer: "saturation"
                    // Picks (variant, source colour, light/dark) remembered per wallpaper
                    // by anod and restored when it comes back; the three above are the
                    // defaults for wallpapers without picks of their own.
                    property bool perWallpaper: true
                    // A pick also becomes that default. Off: defaults are set on their own.
                    property bool pickSetsDefault: true
                    // Which wallpaper sets the colours when each monitor has its own:
                    // "last" (the last one set), "monitor" (colors.monitor's) or
                    // "focused" (the focused monitor's; recoloured as focus moves).
                    property string from: "last"
                    property string monitor: ""
                }

                // Theme source selector. When source === "materialYou", the
                // existing wallpaper-driven pipeline owns Appearance.m3colors.
                // When source === "static", StaticThemeLoader writes
                // Appearance.m3colors from assets/themes/<name>.json (or
                // ~/.config/anoshell/themes/<name>.json — user dir takes
                // precedence on name collision).
                //
                // Property is `name` (not `static`) because `static` is a
                // reserved word in QML's QtQml parser and using it as a
                // property identifier fails to load.
                property JsonObject theme: JsonObject {
                    property string source: "materialYou"  // "materialYou" | "static"
                    property string name: ""                // theme name without .json suffix
                    // dynamicAccent: wallpaper palette + the fixed AnoShell accent for brand
                    // moments | dynamic: wallpaper palette everywhere | fixed: the AnoShell
                    // palette (ano-dark/light); wallpaper changes leave colours alone.
                    property string colorMode: "dynamicAccent"
                    // GTK 3/4 apps take the palette: anod keeps a marked block in
                    // ~/.config/gtk-{3,4}.0/gtk.css (libadwaita colours); off removes it.
                    property bool gtk: true
                    // Qt apps (scripts/colors/applycolor.sh, via qt5ct/qt6ct): "palette"
                    // (Breeze, else Fusion, on qt6ct's palette: running apps follow live), "kvantum"
                    // (a recoloured Kvantum theme, read when an app starts) or "off".
                    property string qt: "palette"
                    // Terminals (applycolor.sh): a generated colours file each, pulled in by one
                    // marked include line in the terminal's own config; off removes that line.
                    property JsonObject terminals: JsonObject {
                        property bool kitty: true
                        property bool ghostty: true
                        property bool foot: true
                        property bool alacritty: true
                    }
                    // Light/dark for your apps (GTK color-scheme, portal-aware Qt apps):
                    // "follow" the shell, or always "light" / "dark".
                    property string appColorScheme: "follow"
                }
            }

            // ═══════════════════════════════════════════════════════════════
            // Bar System
            // ═══════════════════════════════════════════════════════════════
            property JsonObject bar: JsonObject {
                // Ano family: "pill" makes the pill (AnoSpot) the bar; "classic" the
                // full bar. Other families always use the classic bar.
                property string style: "pill"
                property int cornerStyle: 0 // 0: Normal | 1: Floating (adds gaps)
                property bool verbose: false // verbose mode shows more info in bar modules
                property bool morphingPanels: false
                property bool showBackground: true
                // Slide the bar out (and release its exclusive zone) while a window
                // is fullscreen on the same screen; reveal on hovering the edge.
                property bool hideOnFullscreen: true
                property var screenList: []
                // Per-bar `bars[].autoHide` (a mode, or the old true/false; null
                // follows this) overrides mode. EdgeAutoHide, as the pill's.
                property JsonObject autoHide: JsonObject {
                    // "off", "always" or "smart" (tucked only while a window
                    // overlaps the bar). Was `enable` (true = "always"), migrated.
                    // Hidden or smart, the bar reserves no space.
                    property string mode: "off"
                    property int delay: 1000 // ms it stays after the pointer leaves
                    // The pointer must rest this long at the edge before the
                    // bar shows (brushing past it, e.g. to browser tabs, doesn't).
                    property int revealDelay: 150 // ms
                    // A hidden bar comes out for a moment on these (as anoSpot.revealOn).
                    property JsonObject revealOn: JsonObject {
                        property bool notification: true
                        property bool track: true
                        property bool workspace: true
                        property bool volume: true
                        property bool brightness: true
                    }
                }

                property JsonObject workspaces: JsonObject {
                    property int shown: 10
                    // When false (default) only occupied + current workspaces
                    // show, with a ••• button to expand; true shows all `shown`.
                    property bool alwaysShowAll: false
                    // Hovering a workspace button shows its windows; click one to go there.
                    property bool hoverWindows: false
                }

                // Global layout defaults; per-bar bars[].* override these.
                property JsonObject layout: JsonObject {
                    property int height: 42
                    property int radius: 12
                    property int leftSpacing: 8
                    property int centerSpacing: 4
                    property int rightSpacing: 8
                    property int edgePadding: 8
                    property int centerGroupPadding: 5
                    property int centerGroupRadius: 8
                    property bool showCenterBackground: true
                    property bool showSeparators: false
                    // Gap a detached group opens on each side, and the inset of
                    // the floating forms (fit, islands) from the screen edge.
                    property int groupGap: 10
                    property int groupSpacing: 8   // between attached groups
                    property int formMargin: 6
                }
                // Bar form: full (edge to edge) | fit (inset, floating) |
                // islands (every group its own pill) | notch (hugs its content).
                // Per bar: bars[].form; groups and attach state: bars[].groups.
                property string form: "full"
                // Tag shape and workspace pips of a desktop theme, drawn for every bar style
                // (services/BarDressing.qml): "" | chamfer | boxed | neon. A theme sets it too.
                property string dressing: ""

                // Default click/scroll actions per section.
                property JsonObject actions: JsonObject {
                    property string leftClick: "none"
                    property string rightClick: "none"
                    property string centerClick: "overview"
                    property string scrollLeft: "brightness"
                    property string scrollRight: "volume"
                    property string scrollCenter: "workspace"
                }

                // Weather widget shown in the bar / popout.
                property JsonObject weather: JsonObject {
                    property bool enable: false
                    property string city: ""
                    property bool useUSCS: false
                    property int fetchInterval: 15
                    // Official warnings (anod: NWS, MET Norway, DWD, MeteoAlarm)
                    // and a "rain soon" notice from wttr.in's hourly chance of rain.
                    // Quiet hours: notifications go to the history without a popup.
                    // The animated weather scene at the top of the weather panel.
                    property JsonObject scene: JsonObject {
                        property bool enable: true
                        property string look: "flat"   // flat | pixel | soft
                        property real strength: 1.0    // 0.2..1: how strong rain, snow, mist and lightning are
                    }
                    property JsonObject alerts: JsonObject {
                        property bool enable: true
                        property bool rain: false
                        property int rainThreshold: 60   // %
                        property int rainHours: 3
                        property bool quiet: false
                        property string quietFrom: "22:00"
                        property string quietTo: "07:00"
                    }
                }
            }

            // Eye-care screen filter (ScreenFilters): none | grayscale | sepia |
            // high-contrast | protan | deutan | tritan.
            property JsonObject screenFilter: JsonObject {
                property string mode: "none"
                property string last: "grayscale"
            }

            // Productivity (right sidebar cards + a desktop note); all off by default.
            property JsonObject notepad: JsonObject {
                property bool enable: false // tabs kept in ~/.local/share/anoshell/notepad.json
            }
            property JsonObject todo: JsonObject {
                property bool enable: false
                property string file: "" // todo.txt to keep in sync; "" = ~/.local/share/anoshell/todo.txt
            }
            // Screenshots (services/Screenshot.qml) and the card shown after one.
            property JsonObject screenshot: JsonObject {
                property bool copyOnCapture: true      // the image goes on the clipboard at once
                property string previewEdge: "bottomRight" // bottomRight | bottomLeft | topRight | topLeft
                property int previewSeconds: 6         // 0 = the card stays until closed
                property string onTimeout: "keep"      // keep (temp file) | save | delete
                property string saveDir: ""            // "" = ~/Pictures/Screenshots
                property bool freezeRegion: false      // the screen stands still while you pick a region
                property var ocrLanguages: ["eng"]     // tesseract languages for text recognition (Super+Shift+X)
                property string searchEngine: "ddg"    // picture search (Super+Shift+G): a key of plugins/websearch (ddg | g | b | …)
                property string editor: "builtin"      // the Edit button and `screenshot edit`: builtin | satty | swappy
            }
            // Live pins (modules/livePins): parts of windows kept on screen, live.
            property JsonObject livePins: JsonObject {
                property int fps: 10                   // frames a second per pin (1-30)
                property string layer: "top"           // where new pins open: top (above windows) | bottom (desktop)
            }
            // Scratchpad & Pins (services/Scratchpad.qml): notes, to-do, clipboard,
            // calendar and pinned commands, grown from the pill.
            property JsonObject scratchpad: JsonObject {
                property bool enable: false
            }
            // What the control panel shows (standalone, and grown from the pill).
            property JsonObject controlPanel: JsonObject {
                property bool tray: true       // a row with the tray's items, while there are any
                property bool capture: true    // Shot · Text · Rec
            }
            // Screen time (services/ScreenTime.qml → anod screentime.*): local only.
            property JsonObject screenTime: JsonObject {
                property bool enable: false
                property int keepDays: 30      // older days are deleted
                property int idleSeconds: 120  // no input this long = not counted
                property int dailyLimitMinutes: 0   // 0 = no limit; reaching it notifies once a day
                property var appLimits: ({})        // { appId: minutes }
            }
            property JsonObject pomodoro: JsonObject {
                property bool enable: false
                property int focusMinutes: 25
                property int breakMinutes: 5
                property int longBreakMinutes: 15
                property int cyclesBeforeLongBreak: 4
            }
            // Clock panel + alarms (services/Chrono.qml; alarms and world
            // clocks themselves are kept in $XDG_STATE_HOME/anoshell/clock.json).
            property JsonObject clock: JsonObject {
                property bool alarmSound: true  // alarms play a sound even though other shell sounds are off
                property int snoozeMinutes: 10
                property int ringMinutes: 5     // an unanswered alarm stops ringing after this
                property bool showOnLock: true  // next alarm under the lock screen clock
            }
            property JsonObject stickyNotes: JsonObject {
                property bool enable: false
                property bool clickThrough: false // clicks pass through to the windows below
                property int x: 40
                property int y: 80
                property int width: 280
                property int height: 220
            }
            // Actions (services/Actions.qml): macros run from the ring (the
            // first 8), a key or `qs -c ano ipc call actions run <name>`.
            // [{ name, icon, steps: [{ type, … }] }]; Settings → Actions edits them.
            property JsonObject actions: JsonObject {
                property var macros: []
            }

            // Settings itself: show the advanced options (search always finds them).
            property JsonObject settings: JsonObject {
                property bool showAdvanced: false
                // While the Settings overlay is open, blur (shell engine) or dim
                // (awww) the wallpaper a little; windows, bar and pieces stay sharp.
                property bool softenWallpaper: true
                // How Settings opens: "pages" (the rail of pages) or "book" (the Style Book).
                property string style: "pages"
            }

            // First-run welcome: shown once on a fresh config (Settings → Home runs it again).
            property JsonObject onboarding: JsonObject {
                property bool seen: false
            }

            // Pointer theme and size, applied by anod (Settings → Modules → Cursor).
            // theme "" leaves the cursor to your compositor config.
            property JsonObject cursor: JsonObject {
                property string theme: ""
                property int size: 24
                property bool adopted: false // unused (first-start switch removed); kept so older configs validate
                // Hyprland: the pointer moves to what keyboard focus picks (off: cursor:no_warps).
                property bool warp: true
            }
            // niri (anod's managed file): xray on shows only the wallpaper behind
            // translucent surfaces; off blurs what is really there (costs more GPU).
            property JsonObject niri: JsonObject {
                property bool xray: true
            }
            // Where you are (services/Location.qml), for the weather, night light's
            // sunset-to-sunrise schedule and the Bioma pieces' sun and moon. mode "auto":
            // GeoClue, else the IP address; "manual": the values below.
            property JsonObject location: JsonObject {
                property bool enable: true
                property string mode: "auto"
                property bool wifi: true // auto: nearby Wi-Fi access points (beaconDB) before the IP address
                property string city: ""
                property real latitude: 0
                property real longitude: 0
            }

            // Pieces, the desktop widgets (modules/pieces, services/Pieces.qml):
            // cards on a Bottom-layer surface under windows, on a snapping
            // grid, in pages. Off by default: no surface and no piece code
            // until enabled.
            property JsonObject pieces: JsonObject {
                property bool enable: false
                property int cell: 96   // grid cell, logical px
                property int gap: 12    // between cells
                property int fps: 10    // animated pieces (Bioma organisms): frames a second
                // Per screen name: { "page": index, "pages": [[{ uid, id, x, y, w, h, settings }]] }
                // (x/y/w/h in cells). Written by the piece picker and edit mode.
                property var screens: ({})
            }
            // Keyboard layouts in order, [{ layout, variant }] from the XKB catalogue
            // (Settings → Keybinds). anod applies them live and in the managed
            // compositor file; empty leaves your compositor config's layouts.
            property JsonObject keyboard: JsonObject {
                property var layouts: []
            }
            // Desktop icon theme (GTK + qt5ct/qt6ct): "" leaves it alone. The
            // palette ones (anoshell-icons, anoshell-icons-primary) draw folders
            // and file types in the wallpaper's colours and inherit the rest
            // from `base` (services/PaletteThemes.qml). Nothing is switched on
            // until you pick one; `adopted` is unused, kept so older configs validate.
            property JsonObject icons: JsonObject {
                property string theme: ""
                property string base: "Papirus-Dark"
                property bool adopted: false
            }

            // ═══════════════════════════════════════════════════════════════
            // Reader — novel, manga and anime panels (backend: anod's reader)
            // ═══════════════════════════════════════════════════════════════
            property JsonObject reader: JsonObject {
                property bool enable: false
                // Seconds the backend stays up after the last panel closes.
                property int idleTimeout: 120
                // Image cache (decoded pages and covers) in MB.
                property int cacheMB: 64
                // Lists, details and chapter texts kept in memory (entries).
                property int metaCacheEntries: 512
                // Interpreter for providers set to the python backend.
                property string python: "python3"
                property JsonObject novel: JsonObject {
                    property bool enable: true
                    property string edge: "right" // left | right
                }
                property JsonObject manga: JsonObject {
                    property bool enable: true
                    property string edge: "left"
                }
                property JsonObject anime: JsonObject {
                    property bool enable: true
                    property string edge: "left"
                    // anod saves mpv's position per episode (progress.go)
                    property bool resume: true
                    property bool skipIntro: false        // AniSkip
                    property real finishedRatio: 0.9      // watched past this fraction
                    property bool airing: true            // Airing tab + new-episode badges (AniList)
                }
                // Per source: "go" (anod) or "python" (the legacy servers in scripts/reader).
                property JsonObject providers: JsonObject {
                    property JsonObject freewebnovel: JsonObject { property string backend: "go" }
                    property JsonObject weebcentral: JsonObject { property string backend: "go" }
                    property JsonObject allanime: JsonObject { property string backend: "go" }
                }
            }

            // ═══════════════════════════════════════════════════════════════
            // Wallpaper & Background
            // ═══════════════════════════════════════════════════════════════
            property JsonObject background: JsonObject {
                property string wallpaperPath: ""
                // The wallpaper folder: the picker deals from it, Wallhaven saves
                // into it, rotation uses it unless randomize.directory is set.
                // "" = <XDG Pictures folder>/Wallpapers.
                property string wallpaperDir: ""
                // Favourite wallpapers (absolute paths), hearted in the picker.
                property var favourites: []
                // The card-deck picker (modules/wallpaperSelector).
                property JsonObject picker: JsonObject {
                    property bool livePreview: true // videos and animated images play in the preview
                    property string view: "deck" // deck | fan | carousel (L in the picker)
                    // Where the fan's hub was dragged to (fractions of the screen, 0..1; -1 = the default place, left and low)
                    property real fanHubX: -1
                    property real fanHubY: -1
                }
                // Wallhaven search filters. The API key is NOT here: it lives in
                // $XDG_DATA_HOME/anoshell/secrets/wallhaven (0600), set via anod.
                property JsonObject wallhaven: JsonObject {
                    property string categories: "111" // general, anime, people
                    property string purity: "100"     // sfw, sketchy, nsfw (nsfw needs the key)
                    property string sorting: "date_added" // date_added | toplist | views | favorites | random | relevance
                    property string order: "desc"
                    property string topRange: "1M"    // for toplist: 1d 3d 1w 1M 3M 6M 1y
                    property string colors: ""        // one of Wallhaven's colour codes (hex, no #); "" = any
                }
                // How awww fits images (crop | fit | stretch | no); recorded so glass
                // lines up with what's on screen.
                property string resize: "fit"
                // Who draws it: "awww" (default), or "shell" (experimental: transitions,
                // GIF and video drawn by the shell; video pauses when covered).
                property string engine: "awww"
                property JsonObject video: JsonObject {
                    // Decode a video wallpaper on every screen (N× the cost) instead of
                    // only the focused one (the others show a still).
                    property bool allScreens: false
                }
                // Run in order after each wallpaper change (by anod): argv with
                // {image} {mode} {colors}; builtin "cava" recolours cava from pywal.
                // Skipped when not installed, disabled, or in fixed colour mode.
                property var hooks: [
                    { "name": "pywal", "enable": true, "command": ["wal", "-i", "{image}", "-n", "-q"], "timeoutSeconds": 30 },
                    { "name": "swaync", "enable": true, "command": ["swaync-client", "--skip-wait", "--reload-css"], "timeoutSeconds": 5 }, // --skip-wait: without it, a stopped swaync made it wait forever (20 s per wallpaper)
                    { "name": "apps", "enable": true, "command": ["{shell}/scripts/colors/applycolor.sh", "--mode", "{mode}"], "timeoutSeconds": 30 },
                    { "name": "cava", "enable": true, "builtin": "cava" },
                    { "name": "themes", "enable": true, "command": ["~/.config/awww/scripts/awww_generate_themes.sh"], "timeoutSeconds": 30 }
                ]

                // Wallpaper rotation. Property name matches the bundled
                // config.json (`background.randomize.*`) and Wallpapers.qml's
                // readers. Interval is in seconds (not minutes) to match the
                // existing AppearanceConfig slider and bundled defaults.
                property JsonObject randomize: JsonObject {
                    property bool enable: false
                    property string directory: "" // "" = background.wallpaperDir
                    property int interval: 300
                }
                // Wallpaper transition (cross-fade / slide). Read by the
                // wallpaper renderer for the swap animation.
                property JsonObject transition: JsonObject {
                    property bool enable: true
                    property string type: "crossfade"
                    property int duration: 800
                    property string direction: "right"
                }
            }

            // ═══════════════════════════════════════════════════════════════
            // Overview & Task View
            // ═══════════════════════════════════════════════════════════════
            property JsonObject overview: JsonObject {
                property string layout: "SmartGrid" // one of 10 hyprview layouts
                // Window thumbnails in the overview, task view and Alt+Tab list:
                // "off" = one still frame each, "hovered" = the hovered/selected one
                // streams, "all" = all stream (the first 12).
                property string liveThumbnails: "off"
            }

            property JsonObject taskView: JsonObject {
                property string layout: "Hero" // layout for task view (can differ from overview)
            }

            // ═══════════════════════════════════════════════════════════════
            // Notifications
            // ═══════════════════════════════════════════════════════════════
            property JsonObject notifications: JsonObject {
                property int timeout: 7000  // ms — bundled `notifications.timeout` (NotificationPopup reads this)
                property string position: "topRight" // top|bottom + Left|Center|Right
                property int edgeMargin: 8
                property int popupWidth: 380 // the popups' width (280–640); Settings' preview has a handle for it
                property bool expressiveAnimations: true
                property bool silent: false // no popups; notifications still reach the history
                property int maxVisible: 5 // popups on screen at once
                // Desktop entries or app names (any case): silent ones only reach
                // the history (no popup, unread or lock-screen entry); blocked ones are dropped.
                property var silentApps: []
                property var blockedApps: []
                // The persistent history (anod: notifhistory; modules/notificationHistory). path "": $XDG_DATA_HOME/anoshell/notifications.
                property JsonObject history: JsonObject {
                    property bool enable: true
                    property string path: ""
                    property int keepDays: 30      // 0: forever
                    property int maxEntries: 5000  // 0: no limit
                    property int rotateSizeMB: 5   // 0: never rotate
                    property int rotateKeep: 5
                    property var excludeApps: []
                }
            }

            // ═══════════════════════════════════════════════════════════════
            // Media
            // ═══════════════════════════════════════════════════════════════
            property JsonObject media: JsonObject {
                property string preferredPlayer: "" // MPRIS identity substring tracked first; empty = auto
                property bool filterDuplicatePlayers: true
            }

            // ═══════════════════════════════════════════════════════════════
            // Time / Clock / Date
            // ═══════════════════════════════════════════════════════════════
            property JsonObject time: JsonObject {
                property string format: "hh:mm"
                property bool secondPrecision: false
                property string shortDateFormat: "dd/MM"
                property string dateFormat: "dddd, dd/MM"
                property string dateWithYearFormat: "dd/MM/yyyy"
            }

            // ═══════════════════════════════════════════════════════════════
            // Battery thresholds
            // ═══════════════════════════════════════════════════════════════
            property JsonObject battery: JsonObject {
                property int low: 20
                property int critical: 10
                property int suspend: 5
                property int full: 100
                property bool automaticSuspend: false
            }

            // ═══════════════════════════════════════════════════════════════
            // Resources monitor
            // ═══════════════════════════════════════════════════════════════
            property JsonObject resources: JsonObject {
                property int updateInterval: 3000
                property int historyLength: 60
                property string gpuCard: ""            // "card1" or a PCI address; "": the discrete GPU, else the first
                property string temperatureSensor: ""  // a part of the sensor's path; "": the CPU package sensor
            }

            // Bubble Monitor (full screen) and the sidebar's Bubble style
            property JsonObject bubbleMonitor: JsonObject {
                property string mode: "processes" // processes | apps (open windows grouped by app)
                property bool sound: false        // a soft knock when bubbles collide
            }

            // ═══════════════════════════════════════════════════════════════
            // Animations
            // ═══════════════════════════════════════════════════════════════
            property JsonObject animations: JsonObject {
                property bool enable: true
                property real speed: 1.0 // global speed factor
                property bool reducedMotion: false // no looping/ambient motion; transitions stay
                property bool batterySaver: false  // no looping/ambient motion while on battery
            }

            // ═══════════════════════════════════════════════════════════════
            // HUD
            // ═══════════════════════════════════════════════════════════════
            property JsonObject hud: JsonObject {
                property bool enable: true
            }

            // Launcher state
            property JsonObject search: JsonObject {
                property var recentApps: [] // app ids, most recent first
                property var launchCounts: ({}) // { appId: launches }: most-used apps rank higher
                // The launcher's style (services/Launcher.qml): "list" | "wheel" | "trie" | "catalogue".
                property string style: "list"
                property string face: ""           // the wheel's face package; "" = plain
                // The trie's branches: "auto" (the desktop theme's, else organic) | "organic" | "circuit" | "chart" | "constellation".
                property string branchStyle: "auto"
                // Launcher plugin packages that are on (LauncherPlugins; plugins/,
                // ~/.config/anoshell/plugins/), by id.
                property var userPlugins: []
                // Launcher result providers (modules/search/Providers.qml); off = nothing runs.
                property JsonObject plugins: JsonObject {
                    property JsonObject calculator: JsonObject { property bool enable: false }
                    property JsonObject emoji: JsonObject { property bool enable: false }
                    property JsonObject packages: JsonObject {
                        property bool enable: false
                        property string helper: "" // "" = paru, else yay
                    }
                    property JsonObject actions: JsonObject {
                        property bool enable: false
                        property bool enableDangerous: false
                        // { name, icon, command: [argv], dangerous }
                        property var items: [
                            { "name": "Lock screen", "icon": "lock", "command": ["loginctl", "lock-session"], "dangerous": false },
                            { "name": "Suspend", "icon": "bedtime", "command": ["systemctl", "suspend"], "dangerous": false },
                            { "name": "Reboot", "icon": "restart_alt", "command": ["systemctl", "reboot"], "dangerous": true },
                            { "name": "Power off", "icon": "power_settings_new", "command": ["systemctl", "poweroff"], "dangerous": true }
                        ]
                    }
                    property JsonObject schemes: JsonObject { property bool enable: false }
                    property JsonObject looks: JsonObject { property bool enable: false }
                }
            }

            // Translator (left sidebar) language pair
            property JsonObject language: JsonObject {
                property JsonObject translator: JsonObject {
                    property string sourceLanguage: "auto"
                    property string targetLanguage: "en"
                }
            }

            // ═══════════════════════════════════════════════════════════════
            // Session
            // ═══════════════════════════════════════════════════════════════
            property JsonObject session: JsonObject {
                property bool confirmLogout: true
                property bool confirmShutdown: true
                // The power menu package (PowerMenus); "default" is the built-in ring.
                property string powerMenu: "default"
            }

            // Desktop themes (services/DesktopThemes.qml, docs/desktop-themes.md): a theme is a
            // layer over these settings, never written into them.
            property JsonObject desktopTheme: JsonObject {
                property string id: ""   // the package; "" = no theme
                // Each part of the theme on its own; off keeps your own setting for it.
                property JsonObject parts: JsonObject {
                    property bool windows: true
                    property bool bar: true
                    property bool layer: true
                    property bool clock: true
                    property bool effect: true
                    property bool colours: true
                    property bool fonts: true
                    property bool corners: true
                    property bool lock: true
                    property bool power: true
                    property bool launcher: true   // the launcher's wheel face and branch style
                    property bool dressing: true
                }
                property string screenEffect: "subtle"   // subtle | strong | off
            }

            // Removable drives (services/Drives.qml, bar module "drives").
            property JsonObject drives: JsonObject {
                property bool notify: true   // a notification when a drive is plugged in
            }

            // Built-in polkit agent (services/PolkitAuth.qml). polkit takes one
            // agent per session: one already running keeps it.
            property JsonObject polkit: JsonObject {
                property bool enable: true
                // Blur behind the prompt (off: namespace quickshell:polkitPlain,
                // which the bundled compositor configs leave unblurred).
                property bool blur: false
            }

            // Screen-share picker (Hyprland): shown when xdph's
            // custom_picker_binary is scripts/share-picker (Settings → Services
            // writes it). Off: the stock hyprland-share-picker answers.
            property JsonObject sharePicker: JsonObject {
                property bool enable: true
            }

            // ═══════════════════════════════════════════════════════════════
            // Audio protection
            // ═══════════════════════════════════════════════════════════════
            property JsonObject audio: JsonObject {
                property JsonObject protection: JsonObject {
                    property bool enable: true
                    property int maxAllowedIncrease: 10
                    property int maxAllowed: 100
                }
                // cava-backed spectrum (SpectrumService)
                property JsonObject spectrum: JsonObject {
                    property int bars: 32
                    property int frameRate: 60
                }
                // EasyEffects quick toggle + presets (services/EasyEffects.qml)
                property JsonObject easyEffects: JsonObject {
                    property bool enable: false
                }
            }

            // ═══════════════════════════════════════════════════════════════
            // Brightness device override
            // ═══════════════════════════════════════════════════════════════
            property JsonObject light: JsonObject {
                property string device: ""
            }

            // ═══════════════════════════════════════════════════════════════
            // Night light (colour temperature) — consumed by services/NightLight
            // ═══════════════════════════════════════════════════════════════
            property JsonObject nightLight: JsonObject {
                property bool enable: false // the quick toggle: warm now
                property string schedule: "off" // "off" | "sun" (latitude/longitude) | "times" (start–end)
                property int dayTemp: 6500
                property int nightTemp: 4000
                property string start: "20:00"
                property string end: "07:00"
                property int fade: 30 // minutes
                property real gamma: 1.0 // wlsunset -g, hyprsunset -g
                property var outputs: [] // monitor names; empty = all (wlsunset -o; Hyprland always warms all)
            }

            // ═══════════════════════════════════════════════════════════════
            // Sounds
            // ═══════════════════════════════════════════════════════════════
            // Battery sounds + sound effects (services/Sounds.qml; effects all off by default)
            property JsonObject sounds: JsonObject {
                property bool battery: true
                property string theme: "freedesktop"
                property real volume: 0.6
                property bool login: false          // once per session
                property bool notifications: false  // unless the sender brings its own
                property bool panels: false         // a panel opening / closing
                property bool alerts: false         // CPU/RAM over alertThreshold, battery critical
                property int alertThreshold: 90     // %
                property int alertGap: 300          // s a value must stay calm before it sounds again
            }

            // Startup applications, launched once per session by anod
            // (anod/internal/autostart). Entry: {desktopId | command, enabled, delayMs}.
            property JsonObject autostart: JsonObject {
                property var entries: []
            }

            // ═══════════════════════════════════════════════════════════════
            // Hacks — debug/workaround knobs
            // ═══════════════════════════════════════════════════════════════
            property JsonObject hacks: JsonObject {
                property int arbitraryRaceConditionDelay: 100
            }

            // ═══════════════════════════════════════════════════════════════
            // Interactions (scrolling tuning)
            // ═══════════════════════════════════════════════════════════════
            property JsonObject interactions: JsonObject {
                property JsonObject scrolling: JsonObject {
                    property bool fasterTouchpadScroll: false
                    property int touchpadScrollFactor: 100
                    property int mouseScrollFactor: 50
                    property int mouseScrollDeltaThreshold: 120
                }
            }

            // ═══════════════════════════════════════════════════════════════
            // The following top-level objects mirror keys already present in
            // config.json. Without a matching schema entry the JsonAdapter
            // rejects them ("Cannot assign to non-existent property …"), so the
            // settings pages that read them throw and the features never apply.
            // ═══════════════════════════════════════════════════════════════

            // Default apps
            property JsonObject apps: JsonObject {
                property string terminal: "kitty"
                property string fileManager: "nemo"
                property string browser: "zen-browser"
                // Super+D (anos run launcher): "anoshell" (its launcher) | "custom" (launcherCommand, e.g. a rofi script or `vicinae toggle`).
                property string launcher: "anoshell"
                property string launcherCommand: ""   // e.g. ~/.config/rofi/scripts/launcher.sh (~ and $HOME expand)
            }

            // Dropdown terminal (services/DropTerminal.qml): apps.terminal
            // with its own window class, dropped in from a side.
            property JsonObject dropTerminal: JsonObject {
                property string side: "top"   // top | bottom | left | right | center
                property real width: 0.75     // fraction of the screen's free area
                property real height: 0.6
                property string command: ""   // run in it instead of your shell
            }

            // Logged-in user presentation
            property JsonObject user: JsonObject {
                property string avatarPath: ""
            }

            // Preferred shell selector
            property JsonObject shell: JsonObject {
                property string preferred: ""
                // Transparent huge pages for a qs that anod --supervise starts
                // (off: ~100 MB less RSS, no CPU cost; read by anod at start).
                property bool hugePages: false
            }

            // Multi-bar definitions (array of bar configs). Free-form — consumed
            // by BarManager; keep as a plain list so per-bar keys stay flexible.
            property var bars: []

            // System tray
            property JsonObject tray: JsonObject {
                property bool filterPassive: false
                property bool invertPinnedItems: false
                property var pinnedItems: []
                property bool showItemId: false
            }

            // Sidebars
            property JsonObject sidebar: JsonObject {
                property bool instantOpen: false
                // Off: built on open, released 90 s after closing (WarmKeeper).
                property bool keepLeftSidebarLoaded: false
                property bool keepRightSidebarLoaded: false
                // When true (default), a sidebar opens only on the focused
                // monitor; false opens it on every monitor at once.
                property bool onlyOnFocusedMonitor: true
                // The screen edge each sidebar opens from (left|right): the AI &
                // notifications one and the controls one. Both on one edge: opening
                // one closes the other.
                property string leftSide: "left"
                property string rightSide: "right"
                // Sidebar widths (px, 320-640) and panel heights ({id: px}; clamped on load by the panel registry).
                property int leftWidth: 460
                property int rightWidth: 460
                property var panelSizes: ({})
                property bool networkFolded: false // the Network card shows only its title line
                // Movable panels (modules/common/panelModel.js). Empty = never migrated: the first run builds it
                // from right.enabledWidgets once. { side: { tabs: [{name, icon, panels: [ids]}], active }, shelf, known }
                property var panels: ({"left":{"tabs":[],"active":0},"right":{"tabs":[],"active":0},"shelf":[],"known":[]})
                property JsonObject translator: JsonObject {
                    property int delay: 600 // ms of typing pause before translating
                }
                property JsonObject quickSliders: JsonObject {
                    property bool showBrightness: true
                    property bool showVolume: true
                    property bool showMic: false
                }
                property JsonObject right: JsonObject {
                    property var enabledWidgets: [
                        "systemButtons", "quickSliders", "quickToggles",
                        "networkDetail", "media", "notifications", "calendar", "systemInfo"
                    ]
                    property JsonObject systemInfo: JsonObject {
                        property string style: "gauges" // gauges | graphs | rings | bubble
                    }
                }
            }

            // Dock
            property JsonObject dock: JsonObject {
                property bool enable: true
                property string style: "pill"
                // top/bottom/left/right, or "auto": opposite the pill-bar
                // (bar.style pill), bottom otherwise.
                property string position: "auto"
                property int height: 56
                property int iconSize: 40
                property bool pinnedOnStartup: false
                property bool hoverToReveal: true
                property int revealDelay: 150 // ms the pointer rests at the edge before it shows
                property bool magnify: true // icons swell by distance from the pointer and lift
                property bool previews: true // hover a running app: live thumbnails of its windows
                property bool showOnDesktop: true
                property var screenList: []
                property var pinnedApps: ["kitty", "nemo", "zen-browser", "brave-browser"]
            }

            // On-screen display
            property JsonObject osd: JsonObject {
                property int timeout: 1500
                property string position: "bottom"
                property JsonObject indicators: JsonObject {
                    property bool volume: true
                    property bool brightness: true
                    property bool mic: true
                    property bool media: true
                    property bool keyboard: true
                    property bool network: true
                    property bool lockKeys: true
                    property bool micVolume: false
                }
            }

            // Lock screen
            property JsonObject lock: JsonObject {
                // Who locks the session: "shell" (AnoShell, through the session lock protocol, on
                // every compositor that has it) or "external" (hyprlock, swaylock… run externalCommand).
                property string locker: "shell"
                property string externalCommand: "hyprlock"
                // The lock screen package (LockScreens); "default" is the built-in one.
                property string screen: "default"
                // Played as the session locks: none | waves | padlock | portal (skipped with reduced motion).
                property string intro: "none"
                // Arranged lock screens: { <lock screen id>: [elements] } (modules/lock/lockLayout.js);
                // a lock screen with no entry uses its own arrangement.
                property var layouts: ({})
                property JsonObject notifications: JsonObject {
                    property bool enable: false
                    property int maxItems: 5
                }
                property JsonObject osk: JsonObject {
                    property bool enable: false
                }
                property JsonObject statusRow: JsonObject {
                    property bool enable: false
                }
                property JsonObject dim: JsonObject {
                    property bool enable: true
                    property int idleMs: 30000
                    property real opacity: 0.6
                }
                property JsonObject passwordInput: JsonObject {
                    property bool expandOnFocus: true
                }
                // Fingerprint unlock beside the password (fprintd with an
                // enrolled print; modules/lock/pam/fprint). Off by default.
                property JsonObject fingerprint: JsonObject {
                    property bool enable: false
                    property int maxTries: 3
                }
            }

            // Terminal looks and prompt styles (scripts/terminal/apply-terminal.sh, services/TerminalLooks.qml).
            property JsonObject terminal: JsonObject {
                // Looks: a marked include in each terminal's config. Off: none (and taken out again).
                property bool enable: false
                property JsonObject apps: JsonObject {
                    property bool kitty: true
                    property bool foot: true
                    property bool ghostty: true
                    property bool alacritty: true
                }
                property string background: "translucent" // solid | translucent | clear
                property real opacity: 0.85
                property bool blur: true
                property int padding: 12                   // 0–32 px
                property string cursor: "beam"             // block | beam | underline
                // Terminal font, apart from the UI font: "" / 0 leave each terminal's own.
                property JsonObject font: JsonObject {
                    property string family: ""
                    property real size: 0                  // 6–32 pt; 0: the terminal's own
                }
                // own (your prompt, untouched) | segments | minimal; one marked line in each rc file of `shells`.
                property string prompt: "own"
                property var shells: []                    // zsh/bash/fish; empty: your login shell
            }

            // Scrolling workspaces: anod writes these into its managed compositor file.
            // Hyprland: these workspaces use its scrolling layout; mango: these tags its scroller;
            // niri scrolls everywhere. apps: per-app column widths (Hyprland, niri, mango).
            property JsonObject scrolling: JsonObject {
                property var workspaces: []     // [{ id: 3, direction: "right" }] (right | left | down | up)
                property real columnWidth: 0    // 0.1–1 of the screen; 0 = the compositor's own default
                property var apps: []           // [{ app: "firefox", width: 0.8 }]
            }

            // Desktop pet: a duck, a cat or a dog on one screen (modules/pet).
            property JsonObject pet: JsonObject {
                property bool enable: false
                property string kind: "duck" // duck | cat | dog
                property string screen: ""   // output name; "" = the focused one when it appears
                property int size: 128       // 64–256 px
                property JsonObject colors: JsonObject {
                    property string duck: "white"   // white | mallard | apricot
                    property string cat: "tabby"    // tabby | black | calico
                    property string dog: "golden"   // golden | tuxedo | brown
                }
                property bool sound: false   // its call, at the effects volume; silent with Do not disturb
                property bool chase: true    // now and then walk to the pointer (where the compositor reports it)
                property string layer: "above" // above (over windows) | below (on the desktop, behind them) | auto (behind while a panel, a maximised window or a window being moved is there)
            }

            // Screen corners (hot corners)
            // Corner revolver: a quarter cylinder of quick actions in a hot corner (replaces that screen corner).
            property JsonObject revolver: JsonObject {
                property bool enable: false
                property string corner: "bottomLeft" // topLeft | topRight | bottomLeft | bottomRight
                property int dwellMs: 90
                // Up to 12, three per quarter; ids from Settings, or "macro:<name>".
                property var actions: ["lock", "wallpaperPicker", "shuffleWallpaper", "nightLight", "settings", "restartShell"]
            }

            // Workspace disc: a revolver cylinder of workspaces peeking from a screen corner (modules/workspaceDisc).
            // Refused in a corner the revolver or a hot corner uses (services/WorkspaceDisc.qml says why).
            property JsonObject workspaceDisc: JsonObject {
                property bool enable: false
                property string corner: "bottomRight" // topLeft | topRight | bottomLeft | bottomRight (also set by dragging it)
                property string skin: "cog" // cog | waterwheel | gris
                property bool expressive: true // one chamber per live workspace (at least minWorkSpaceAmount)
                property int workSpaceAmount: 6 // 3–10 chambers when not expressive
                property int minWorkSpaceAmount: 1 // 1–10
                property int discRadius: 55 // 36–96 px; also the rim drag in arrange mode
                property int peekOffset: 20 // 6–48 px: how far the closed disc shows out of its corner
                property string visibility: "always" // always | auto (tucks away after hideAfter s)
                property int hideAfter: 4 // 1–120 s
                property bool revealOnSwitch: true
                property bool revealOnHover: true
                property bool openOnSwitch: false // opens out for a moment on a switch
            }

            property JsonObject screenCorners: JsonObject {
                property bool enable: false
                property int dwellMs: 300
                property int hitSize: 2
                property JsonObject actions: JsonObject {
                    property string topLeft: "sidebarLeftOpen"
                    property string topRight: "sidebarRightOpen"
                    property string bottomLeft: "overviewOpen"
                    property string bottomRight: "settingsOpen"
                }
            }

            // Calendar + external sync
            property JsonObject calendar: JsonObject {
                property int upcomingDays: 7
                property JsonObject externalSync: JsonObject {
                    property bool enable: false
                    property int refreshMinutes: 15
                    property var sources: []
                }
                // User-created calendar events (add/edit, recurring, reminders).
                property JsonObject events: JsonObject {
                    property bool enable: true
                }
                // Public holidays shown in the calendar (dots + labels), fetched
                // per country+year and cached. Primary source Nager.Date (no key);
                // AbstractAPI is an optional fallback when an API key is set.
                property JsonObject holidays: JsonObject {
                    property bool enable: false
                    // ISO-3166 alpha-2 country. Empty + auto ⇒ detect by IP.
                    property string country: ""
                    // Auto-detect the country via IP geolocation (ip-api.com, no
                    // key). When false, `country` is used verbatim. Falls back to
                    // `fallbackCountry` if detection fails.
                    property bool autoDetect: true
                    property string fallbackCountry: "TZ"
                    // Optional AbstractAPI key; enables the fallback provider used
                    // when Nager.Date has no data / errors for a country.
                    property string abstractApiKey: ""
                    // Dot/label colour for holiday entries in the calendar.
                    property string color: "#E06C75"
                }
            }

            // Network usage + hotspot
            property JsonObject network: JsonObject {
                // Which panel the network/Bluetooth entry points open:
                // "classic" (inline pickers) or "orbit" (the NetworkOrbit panel).
                property string panelStyle: "classic"
                // Wi-Fi names shown as dots everywhere (hover a row or tile for the name).
                property bool maskNames: false
                // Network names left out of the Wi-Fi lists (only the lists).
                property var hiddenNetworks: []
                property JsonObject usage: JsonObject {
                    property bool enable: false
                    property int intervalMs: 1000
                    property int historyLength: 30
                }
                property JsonObject hotspot: JsonObject {
                    property string ssid: "AnoHotspot"
                    property string password: ""
                    // Don't broadcast the name: devices have to type it to join.
                    property bool hidden: false
                }
            }

            // VPN
            property JsonObject vpn: JsonObject {
                property bool enable: true
                property bool notifyOnChange: true
                property var providers: []
            }

            // Power profiles
            property JsonObject powerProfiles: JsonObject {
                property bool restoreOnStart: true
                property string preferredProfile: ""
            }

            // Game mode
            // Game mode: enable shows the bar indicator; gamemoded is
            // watched over D-Bus (no polling).
            property JsonObject gameMode: JsonObject {
                property bool enable: false
            }

            // Atelier (Settings → Atelier, services/Atelier.qml, anod atelier.*):
            // online catalogs (https index.json URLs). The community catalog is
            // added here once it exists.
            property JsonObject atelier: JsonObject {
                property var catalogs: []
            }

            // "What's playing?" via songrec (services/MusicRecognition.qml)

            property JsonObject musicRecognition: JsonObject {
                property bool enable: false
                property int seconds: 8
                property string source: "output"   // output | mic
            }

            // Device event pills (services/DeviceEvents.qml)
            property JsonObject deviceEvents: JsonObject {
                property bool enable: true
                property bool bluetooth: true
                property bool usb: true
                property bool audio: true
                property bool displays: true
            }

            // KDE Connect (services/KdeConnect.qml, bar module "kdeconnect"):
            // phones paired in kdeconnectd. Off: nothing runs. device: the id
            // the bar and actions use ("" = the first reachable paired one).
            property JsonObject kdeConnect: JsonObject {
                property bool enable: false
                property string device: ""
            }

            // Pending package updates (services/Updates.qml, bar module "updates")
            // and AnoShell's own updates (channel, autoCheck: anod's daily
            // check, services/ShellUpdates.qml, Settings → Updates)
            property JsonObject updates: JsonObject {
                property bool enable: false
                property int intervalMin: 120
                property string command: ""      // "" = AUR helper -Syu, else sudo pacman -Syu
                property string channel: "stable" // stable (newest release) | dev (the dev branch)
                property bool autoCheck: true    // anod checks the channel once a day
            }

            // Performance mode (services/GameMode.qml): what turns it on and
            // what it stops while it lasts.
            property JsonObject performance: JsonObject {
                property bool onGameMode: true
                property bool onFullscreen: false
                property bool stopAnimations: true
                property bool stopBlur: true
                property bool stopVisualizers: true
                property bool holdPopups: true
                property bool stopShadows: true
                property bool hidePieces: true
                property bool slowPolling: true
                // Hyprland options turned while it lasts and put back after
                // (services/hyprperf.js); nothing on other compositors.
                property bool hyprAnimations: true
                property bool hyprBlur: true
                property bool hyprShadows: true
                property bool hyprGaps: false
                property bool hyprRounding: false
                property bool hyprTearing: false
                property int pollInterval: 10000   // ms, resource polling while slowed
                property var apps: []              // app-id globs (case-insensitive) that turn it on while open
                property bool manual: false        // turned on by hand (kept across restarts)
            }

            // Focus time tracker
            property JsonObject focusTime: JsonObject {
                property bool enable: true
                property var excludeApps: ["Quickshell", "Locked", "Desktop", "Unknown"]
            }

            // anod event hooks: a shell command per event, run by anod with
            // ANO_EVENT and ANO_<KEY> data in the environment (docs/anod.md).
            property JsonObject hooks: JsonObject {
                property bool enable: true
                property int timeoutSeconds: 10
                property int batteryThreshold: 20 // battery_changed also fires when crossing this %
                property string started: ""
                property string wallpaperChanged: ""
                property string themeModeChanged: ""
                property string sessionLocked: ""
                property string sessionUnlocked: ""
                property string loggingOut: ""
                property string rebooting: ""
                property string shuttingDown: ""
                property string wifiChanged: ""
                property string bluetoothChanged: ""
                property string batteryChanged: ""
                property string powerProfileChanged: ""
            }

            // Display manager
            property JsonObject displayManager: JsonObject {
                property bool enable: true
            }

            // Alt-tab window switcher
            property JsonObject altSwitcher: JsonObject {
                // fan: cards on an arc from the pill's edge | list | fullscreen (overview)
                property string style: "fan"
                property bool enableAnimation: true
                property int animationDurationMs: 200
                property bool useMostRecentFirst: true
                property bool compactStyle: false
                property real backgroundOpacity: 0.85
                property int maxVisible: 7
                property real scrimDim: 0 // % dim behind the switcher; 0 = none
            }

            // Lyrics
            property JsonObject lyrics: JsonObject {
                property bool enable: false
                property bool visible: true
                property string backend: "Auto"
                property string dir: "~/.config/anoshell/lyrics"
            }

            // AI assistant
            // AI sidebar, served by anod (internal/ai). Keys never live here:
            // anod keeps them in secrets/ai-<providerId>.
            property JsonObject ai: JsonObject {
                property string defaultEngine: "http"   // http | pi | acp
                property string defaultMode: "chat"     // chat | work
                // "<providerId>/<modelId>"; "" (pick automatically), an old bare
                // id or a provider without a key falls back to the first model
                // of the first provider with a key (anod says which at ai.new)
                property string defaultModel: ""
                // work mode: "net" (safety net: approval cards) | "wall" (also inside a
                // bubblewrap sandbox; needs bwrap and a project folder)
                property string protection: "net"
                property var providers: []              // [{id, type: openai|anthropic|gemini, name, baseUrl}]
                // ACP agents ("your own harness"): [{id, name, command, args[], envSecrets[], stateDirs[]}]
                // (stateDirs: "~/x" paths it may write inside the security wall; "~/x/" a folder);
                // command is a list (argv) or a string split into words (quotes, no shell);
                // envSecrets names come from secrets/ai-env-<name in lower case>. Presets
                // (claude-code-acp, gemini --experimental-acp, codex-acp, opencode acp) are
                // added when on PATH.
                property var harnesses: []
                property var piExtensions: []           // extension sources enabled for pi work mode
                // work mode: reads here always ask, even inside home (and are never
                // remembered); "~/x" paths (folders cover what's in them, * globs) or
                // bare file names matched anywhere. AnoShell's secrets always count.
                property var sensitivePaths: ["~/.ssh", "~/.gnupg", "~/.pi/agent/auth*", "~/.netrc", "~/.aws", "~/.config/gh",
                    "~/.docker/config.json", "~/.local/share/keyrings", "~/.password-store",
                    "~/.mozilla", "~/.zen", "~/.config/chromium", "~/.config/google-chrome",
                    "~/.config/BraveSoftware", "~/.config/vivaldi", ".env", ".env.*"]
                property string piProgram: "pi"        // the pi build AI chats run: pi, pi-bolt, or a path
                property bool piChatExtensions: false   // pi chat mode loads your pi extensions, skills, context files (and their models)
                property bool showStats: false
                property var tabs: []                   // open chat ids, in tab order
                property real temperature: 0.5
                property string systemPrompt: "You are a helpful assistant integrated into a Linux desktop shell called Ano. Be concise and use markdown formatting."
                property var models: ({})               // old client: still parsed, unused
                property var extraModels: []            // old client: still parsed, unused
            }

            // AnoSpot floating media/status pill
            // Screen recording: which installed recorder to use ("auto" picks the
            // first of gpu-screen-recorder, wl-screenrec, wf-recorder), where
            // files go (empty: ~/Videos), and whether to record desktop audio.
            property JsonObject recording: JsonObject {
                property string backend: "auto"
                property string dir: ""
                property bool audio: false          // older switch: "system" when audioSource is ""
                property string audioSource: ""     // none | system | mic | both
                property int fps: 60
            }

            property JsonObject anoSpot: JsonObject {
                property bool enable: false
                property string position: "bottom"
                property int widthPx: 420
                property int heightPx: 36
                // Slide into the edge while a window is fullscreen on that
                // screen; hovering the edge brings it back.
                property bool hideOnFullscreen: true
                // Float as its own rounded pill with a gap, even when the
                // connected frame is on (otherwise it fuses into the frame).
                property bool floating: false
                // On a bar's edge: nest inside the bar's band instead of beside it.
                property bool inBar: false
                // "off", "always" (tucked into its edge until the pointer rests
                // there) or "smart" (tucked only while a window overlaps it).
                // true from the old switch is migrated to "always".
                property string autoHide: "off"
                // ms the pointer rests on the edge before a hidden pill shows.
                property int revealDelay: 150
                // A hidden pill comes out for a moment on these (not over a
                // focused fullscreen window, unless a critical notification).
                property JsonObject revealOn: JsonObject {
                    property bool notification: true
                    property bool track: true
                    property bool workspace: true
                    property bool volume: true
                    property bool brightness: true
                }
                // Pill only: no bar and no dock; the pill is the whole shell chrome.
                property bool pillOnly: false
                property bool showMpris: true
                property bool showNotification: true
                property bool showRecording: true
                property bool showClockWeather: true
                property bool showBattery: true
                property bool showWorkspace: true
                // Live activities on the status face: a running timer
                // (services/Pomodoro), the camera/microphone in use (services/Privacy).
                property bool showTimer: true
                property bool showPrivacy: true
                property int notificationTimeoutMs: 4000
                property JsonObject actions: JsonObject {
                    property string leftClick: "mediaControls"
                    property string rightClick: "controlPanel"
                    property string middleClick: "anoview"
                    property string scrollOnMpris: "audio"
                }
                property JsonObject eventBorder: JsonObject {
                    property bool enable: true
                    property int holdMs: 1500
                    property var events: ["notification", "track", "recording", "workspace"]
                }
                property bool draggable: true
                property bool acceptDrops: true
                property string stashDir: ""
                property var dropTargets: []
                // The stash popout as a shelf: this many newest clipboard
                // entries and screenshots beside the pins (0: pins only).
                property int shelfSize: 8
                property bool showLyrics: false
                // Status zones (track, notification, battery) collapse to their icon
                // and open on hover.
                property bool accordion: true
                // Bar modules (BarModuleLoader ids: "drives", "privacy", …) shown
                // on the status face after the built-in zones.
                property var modules: []
                // Resting faces, switched by horizontal swipe / shift-wheel. Status
                // is always first; media/spectrum need a player, lyrics the
                // lyrics service.
                property JsonObject faces: JsonObject {
                    property bool media: true
                    property bool spectrum: false
                    property bool lyrics: false
                }
                // Clicking grows the pill into these surfaces (same component as
                // the standalone panel) instead of opening the panel.
                // States the pill morphs into for a moment; the ones it takes the
                // standalone OSD doesn't show.
                property JsonObject transients: JsonObject {
                    property bool volume: true
                    property bool brightness: true
                    property bool mic: true
                    property bool keyboard: true
                    property bool notification: true
                    property bool charging: true
                    property bool recording: true
                    property bool device: true
                    property bool download: true
                    property bool screenshot: true
                    property bool media: true   // a new track's title
                }
                property JsonObject growInto: JsonObject {
                    property bool mediaControls: false
                    property bool controlPanel: false
                    property bool calendar: false
                    property bool power: true
                }
                property JsonObject workspaceHoverPreview: JsonObject {
                    property bool enable: true
                    property int openDelayMs: 200
                    property int closeDelayMs: 300
                    // Every workspace's windows instead of this screen's current one.
                    property bool allWorkspaces: false
                    property int thumbnailWidth: 180
                    property int thumbnailHeight: 110
                }
            }
        }
    }

    // User per-machine config delta at ~/.config/anoshell/config.json.
    // The Settings UI writes here (via setNestedValue → _writeUserDelta).
    // External edits (text editor, git pull, scp from another machine) are
    // picked up via watchChanges: the reload re-applies the delta on top of
    // the bundled-defaults snapshot.
    //
    // Echoes: our own write fires the watcher too; the reload finds the text
    // we wrote (_diskText) and stops there. An outside edit that lands while
    // a write is pending is merged with it (_userFileLoaded), not overwritten.
    FileView {
        id: userOverrideFileView
        path: root.userOverridePath
        watchChanges: true
        // Missing file is the expected state for users who haven't
        // customised anything yet — suppress the read-error noise.
        printErrors: false
        // Writes go via setText() in _writeUserDelta — never via an adapter.
        onFileChanged: {
            // Hold writes until the reload has read (and merged) it.
            root._diskStale = true;
            userReloadTimer.restart();
        }
        onLoaded: root._userFileLoaded(userOverrideFileView.text() || "")
        onLoadFailed: error => {
            if (error === FileViewError.FileNotFound) root._userFileLoaded("")
            else root._diskStale = false;
        }
    }

    // Read and change settings from scripts (and the anos CLI) in-process, as
    // Settings does. Values are JSON:
    //   qs -c ano ipc call config get dock.position        -> "auto"
    //   qs -c ano ipc call config set dock.position '"top"'
    IpcHandler {
        target: "config"
        function get(key: string): string {
            let v = root.options
            for (const k of key.split(".")) { if (v === undefined || v === null) break; v = v[k] }
            try { return JSON.stringify(v ?? null) } catch (e) { return "null" }
        }
        // Back to the shipped default (out of your config file).
        function reset(key: string): string {
            if (!root.isDeclared(key)) return `error: ${key} is not a setting`
            root.resetToDefault(key)
            return "ok"
        }
        // Undo the last change recorded while Settings or Customize was open.
        function undo(): string { return root.undo() || "nothing to undo" }
        function set(key: string, json: string): string {
            let v
            try { v = JSON.parse(json) } catch (e) { return `error: value is not JSON (${e})` }
            if (!root.isDeclared(key)) return `error: ${key} is not a setting`
            // A list setting takes a list. (`qs ipc call` splits an argument
            // that starts with "[" into several: start it with a space.)
            const [cp, cl] = root._walkPath(root.options, key, false)
            if (cp && root._isArrayLike(cp[cl]) && !Array.isArray(v))
                return `error: ${key} is a list: pass a JSON array, starting with a space (' ["a","b"]') so qs doesn't split it`
            // Edges go through the swap rule (pill and dock never share one).
            if ((key === "anoSpot.position" || key === "dock.position") && root.edgeMover) root.edgeMover(key === "dock.position" ? "dock" : "pill", v)
            else root.setNestedValue(key, v)
            return "ok"
        }
    }
}
