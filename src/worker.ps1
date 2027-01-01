$ErrorActionPreference = 'Stop'
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
[Console]::InputEncoding = $utf8NoBom
[Console]::OutputEncoding = $utf8NoBom

$null = Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing

$null = Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;

public static class AnvilWin32 {
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hWnd, out RECT lpRect);
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint pid);
    [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
    [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint idAttach, uint idAttachTo, bool fAttach);
    [DllImport("user32.dll")] public static extern bool SetCursorPos(int X, int Y);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr value);
    [DllImport("user32.dll", SetLastError = true)] public static extern uint SendInput(uint nInputs, INPUT[] pInputs, int cbSize);

    [StructLayout(LayoutKind.Sequential)]
    public struct RECT {
        public int Left, Top, Right, Bottom;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct INPUT {
        public uint type;
        public InputUnion U;
    }

    [StructLayout(LayoutKind.Explicit)]
    public struct InputUnion {
        [FieldOffset(0)] public MOUSEINPUT mi;
        [FieldOffset(0)] public KEYBDINPUT ki;
        [FieldOffset(0)] public HARDWAREINPUT hi;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct MOUSEINPUT {
        public int dx, dy;
        public uint mouseData, dwFlags, time;
        public IntPtr dwExtraInfo;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct KEYBDINPUT {
        public ushort wVk, wScan;
        public uint dwFlags, time;
        public IntPtr dwExtraInfo;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct HARDWAREINPUT {
        public uint uMsg;
        public ushort wParamL, wParamH;
    }

    public static void InitDpi() {
        try {
            if (!SetProcessDpiAwarenessContext(new IntPtr(-4))) {
                SetProcessDPIAware();
            }
        } catch {
            try { SetProcessDPIAware(); } catch {}
        }
    }

    public static bool FocusHwnd(IntPtr hwnd) {
        if (hwnd == IntPtr.Zero || !IsWindow(hwnd)) return false;
        if (IsIconic(hwnd)) ShowWindow(hwnd, 9);
        IntPtr fg = GetForegroundWindow();
        uint pid;
        uint fgTid = fg != IntPtr.Zero ? GetWindowThreadProcessId(fg, out pid) : 0;
        uint curTid = GetCurrentThreadId();
        if (fgTid != 0 && fgTid != curTid) AttachThreadInput(curTid, fgTid, true);
        bool ok = SetForegroundWindow(hwnd);
        BringWindowToTop(hwnd);
        if (fgTid != 0 && fgTid != curTid) AttachThreadInput(curTid, fgTid, false);
        return ok || GetForegroundWindow() == hwnd;
    }

    public static void MouseClick(int x, int y, string kind) {
        SetCursorPos(x, y);
        System.Threading.Thread.Sleep(20);
        uint down = kind == "right" ? 0x0008u : 0x0002u;
        uint up   = kind == "right" ? 0x0010u : 0x0004u;
        int sz = Marshal.SizeOf(typeof(INPUT));
        if (kind == "double") {
            INPUT[] arr = new INPUT[4];
            for (int i = 0; i < 4; i++) {
                arr[i].type = 0;
                arr[i].U.mi.dwFlags = (i % 2 == 0) ? 0x0002u : 0x0004u;
            }
            SendInput(4, arr, sz);
        } else {
            INPUT[] arr = new INPUT[2];
            arr[0].type = 0; arr[0].U.mi.dwFlags = down;
            arr[1].type = 0; arr[1].U.mi.dwFlags = up;
            SendInput(2, arr, sz);
        }
    }

    public static void MouseScroll(int delta, bool horizontal) {
        int sz = Marshal.SizeOf(typeof(INPUT));
        INPUT[] arr = new INPUT[1];
        arr[0].type = 0;
        arr[0].U.mi.dwFlags = horizontal ? 0x1000u : 0x0800u;
        arr[0].U.mi.mouseData = unchecked((uint)delta);
        SendInput(1, arr, sz);
    }

    public static void SendVk(ushort vk, bool extended, bool up) {
        int sz = Marshal.SizeOf(typeof(INPUT));
        INPUT[] arr = new INPUT[1];
        arr[0].type = 1;
        arr[0].U.ki.wVk = vk;
        arr[0].U.ki.dwFlags = (extended ? 0x0001u : 0u) | (up ? 0x0002u : 0u);
        SendInput(1, arr, sz);
    }

    public static void SendUnicodeString(string text) {
        if (string.IsNullOrEmpty(text)) return;
        int sz = Marshal.SizeOf(typeof(INPUT));
        var list = new System.Collections.Generic.List<INPUT>(text.Length * 2);
        for (int i = 0; i < text.Length; i++) {
            char c = text[i];
            if (c == '\r') {
                if (i + 1 < text.Length && text[i + 1] == '\n') i++;
                INPUT d = new INPUT { type = 1 };
                d.U.ki.wVk = 0x0D;
                INPUT u = new INPUT { type = 1 };
                u.U.ki.wVk = 0x0D; u.U.ki.dwFlags = 0x0002u;
                list.Add(d); list.Add(u);
                continue;
            }
            if (c == '\n') {
                INPUT d = new INPUT { type = 1 };
                d.U.ki.wVk = 0x0D;
                INPUT u = new INPUT { type = 1 };
                u.U.ki.wVk = 0x0D; u.U.ki.dwFlags = 0x0002u;
                list.Add(d); list.Add(u);
                continue;
            }
            if (c == '\t') {
                INPUT d = new INPUT { type = 1 };
                d.U.ki.wVk = 0x09;
                INPUT u = new INPUT { type = 1 };
                u.U.ki.wVk = 0x09; u.U.ki.dwFlags = 0x0002u;
                list.Add(d); list.Add(u);
                continue;
            }
            INPUT dn = new INPUT { type = 1 };
            dn.U.ki.wScan = (ushort)c;
            dn.U.ki.dwFlags = 0x0004u;
            INPUT up = new INPUT { type = 1 };
            up.U.ki.wScan = (ushort)c;
            up.U.ki.dwFlags = 0x0004u | 0x0002u;
            list.Add(dn); list.Add(up);
        }
        int idx = 0;
        while (idx < list.Count) {
            int batch = Math.Min(128, list.Count - idx);
            INPUT[] chunk = list.GetRange(idx, batch).ToArray();
            SendInput((uint)batch, chunk, sz);
            idx += batch;
            if (idx < list.Count) System.Threading.Thread.Sleep(5);
        }
    }
}
"@

[AnvilWin32]::InitDpi()

$script:UiRefs = @{}
$script:ShotSeq = 0

function Trunc-Str([string]$s, [int]$max) {
    if ([string]::IsNullOrEmpty($s)) { return '' }
    $clean = ($s -replace '[\r\n\t]+', ' ').Trim()
    if ($clean.Length -gt $max) { return $clean.Substring(0, $max) }
    return $clean
}

function Safe-Bounds($rect) {
    try {
        if ($null -eq $rect -or [double]::IsInfinity($rect.Left) -or [double]::IsInfinity($rect.Top) -or
            [double]::IsNaN($rect.Left) -or [double]::IsNaN($rect.Top) -or
            [double]::IsInfinity($rect.Width) -or [double]::IsInfinity($rect.Height)) {
            return $null
        }
        $w = [int][Math]::Round($rect.Width)
        $h = [int][Math]::Round($rect.Height)
        if ($w -le 0 -or $h -le 0) { return $null }
        return [ordered]@{
            x = [int][Math]::Round($rect.Left)
            y = [int][Math]::Round($rect.Top)
            w = $w
            h = $h
        }
    } catch {
        return $null
    }
}

function Get-ProcName([int]$procId, $cache) {
    if ($procId -le 0) { return '' }
    if ($cache.ContainsKey($procId)) { return $cache[$procId] }
    $name = try { [System.Diagnostics.Process]::GetProcessById($procId).ProcessName } catch { '' }
    $cache[$procId] = $name
    return $name
}

function List-TopWindows([string]$filter, [bool]$includeEmpty) {
    $root = [System.Windows.Automation.AutomationElement]::RootElement
    $walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker
    $fg = [AnvilWin32]::GetForegroundWindow()
    $procCache = @{}
    $list = New-Object System.Collections.Generic.List[object]
    $filterLow = if ([string]::IsNullOrWhiteSpace($filter)) { '' } else { $filter.Trim().ToLowerInvariant() }

    $el = $walker.GetFirstChild($root)
    while ($null -ne $el) {
        try {
            $cur = $el.Current
            $hwndInt = [int64]$cur.NativeWindowHandle
            if ($hwndInt -ne 0) {
                $hwndPtr = [IntPtr]$hwndInt
                if ([AnvilWin32]::IsWindowVisible($hwndPtr)) {
                    $title = Trunc-Str $cur.Name 160
                    $proc = Get-ProcName $cur.ProcessId $procCache
                    if ($includeEmpty -or -not [string]::IsNullOrEmpty($title)) {
                        $matched = $true
                        if ($filterLow -ne '') {
                            $matched = $title.ToLowerInvariant().Contains($filterLow) -or $proc.ToLowerInvariant().Contains($filterLow)
                        }
                        if ($matched) {
                            $b = Safe-Bounds $cur.BoundingRectangle
                            if ($null -ne $b) {
                                $isMin = [AnvilWin32]::IsIconic($hwndPtr)
                                $isMax = [AnvilWin32]::IsZoomed($hwndPtr)
                                $isAct = ($hwndPtr -eq $fg)
                                $list.Add([ordered]@{
                                    hwnd      = $hwndInt
                                    pid       = $cur.ProcessId
                                    process   = $proc
                                    title     = $title
                                    active    = $isAct
                                    minimized = $isMin
                                    maximized = $isMax
                                    bounds    = $b
                                })
                            }
                        }
                    }
                }
            }
        } catch {}
        try { $el = $walker.GetNextSibling($el) } catch { break }
    }

    $sorted = New-Object System.Collections.Generic.List[object]
    foreach ($item in $list) { if ($item.active) { $sorted.Add($item) } }
    foreach ($item in $list) { if (-not $item.active) { $sorted.Add($item) } }
    return [ordered]@{
        ok          = $true
        count       = $sorted.Count
        active_hwnd = [int64]$fg
        windows     = $sorted.ToArray()
    }
}

function Find-WindowElement([object]$hwndArg, [string]$target) {
    if ($null -ne $hwndArg -and [int64]$hwndArg -ne 0) {
        $ptr = [IntPtr][int64]$hwndArg
        if (-not [AnvilWin32]::IsWindow($ptr)) {
            throw "jendela hwnd=$hwndArg tidak valid atau sudah ditutup"
        }
        return [System.Windows.Automation.AutomationElement]::FromHandle($ptr)
    }

    if (-not [string]::IsNullOrWhiteSpace($target)) {
        $wins = List-TopWindows $target $true
        $arr = $wins.windows
        if ($arr.Count -eq 0) {
            throw "jendela yang cocok dengan '$target' tidak ditemukan"
        }
        $ptr = [IntPtr][int64]$arr[0].hwnd
        return [System.Windows.Automation.AutomationElement]::FromHandle($ptr)
    }

    $fg = [AnvilWin32]::GetForegroundWindow()
    if ($fg -eq [IntPtr]::Zero) {
        throw "tidak ada jendela aktif (foreground window)"
    }
    return [System.Windows.Automation.AutomationElement]::FromHandle($fg)
}

function Inspect-Window($req) {
    $winEl = Find-WindowElement $req.hwnd $req.target
    $winCur = $winEl.Current
    $hwndInt = [int64]$winCur.NativeWindowHandle
    $procCache = @{}
    $proc = Get-ProcName $winCur.ProcessId $procCache
    $winBounds = Safe-Bounds $winCur.BoundingRectangle

    $maxDepth = if ($null -ne $req.max_depth) { [Math]::Max(1, [Math]::Min(20, [int]$req.max_depth)) } else { 8 }
    $maxElems = if ($null -ne $req.max_elements) { [Math]::Max(5, [Math]::Min(150, [int]$req.max_elements)) } else { 65 }
    $filterLow = if ([string]::IsNullOrWhiteSpace($req.filter)) { '' } else { $req.filter.Trim().ToLowerInvariant() }

    $walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker
    $script:UiRefs = @{}
    $elems = New-Object System.Collections.Generic.List[object]

    $queue = New-Object System.Collections.Generic.Queue[object]
    $queue.Enqueue(@{ el = $winEl; depth = 0 })

    $visited = 0
    $maxVisited = 1500
    $nextId = 1
    $interactiveRoles = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($r in @('Button','Edit','Document','CheckBox','RadioButton','ComboBox','ListItem','MenuItem','TabItem','Hyperlink','Slider','Spinner','TreeItem','SplitButton','DataItem')) {
        [void]$interactiveRoles.Add($r)
    }
    $containerRoles = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($r in @('Tree','ToolBar','MenuBar','List','Tab','Pane','Group')) {
        [void]$containerRoles.Add($r)
    }

    while ($queue.Count -gt 0 -and $elems.Count -lt $maxElems -and $visited -lt $maxVisited) {
        $node = $queue.Dequeue()
        $el = $node.el
        $depth = [int]$node.depth
        $visited++

        if ($depth -gt 0) {
            try {
                $c = $el.Current
                if (-not $c.IsOffscreen) {
                    $b = Safe-Bounds $c.BoundingRectangle
                    if ($null -ne $b) {
                        $role = $c.ControlType.ProgrammaticName -replace '^ControlType\.', ''
                        $name = Trunc-Str $c.Name 100
                        $autoId = Trunc-Str $c.AutomationId 60

                        $valStr = $null
                        $vpObj = $null
                        if (-not $c.IsPassword -and $el.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$vpObj)) {
                            $valStr = Trunc-Str $vpObj.Current.Value 80
                        }

                        $toggleStr = $null
                        $tpObj = $null
                        if ($el.TryGetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern, [ref]$tpObj)) {
                            $toggleStr = $tpObj.Current.ToggleState.ToString()
                        }

                        $selBool = $null
                        $spObj = $null
                        if ($el.TryGetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern, [ref]$spObj)) {
                            if ($spObj.Current.IsSelected) { $selBool = $true }
                        }

                        $isUseful = $interactiveRoles.Contains($role) -or
                                    ($containerRoles.Contains($role) -and ($name -ne '' -or $autoId -ne '')) -or
                                    ($null -ne $valStr -and $valStr -ne '') -or
                                    ($null -ne $toggleStr) -or
                                    ($role -eq 'Text' -and $name -ne '')

                        if ($isUseful) {
                            $matchesFilter = $true
                            if ($filterLow -ne '') {
                                $vLow = if ($null -ne $valStr) { $valStr.ToLowerInvariant() } else { '' }
                                $matchesFilter = $name.ToLowerInvariant().Contains($filterLow) -or
                                                 $autoId.ToLowerInvariant().Contains($filterLow) -or
                                                 $role.ToLowerInvariant().Contains($filterLow) -or
                                                 $vLow.Contains($filterLow)
                            }
                            if ($matchesFilter) {
                                $id = $nextId++
                                $script:UiRefs[[string]$id] = $el
                                $item = [ordered]@{
                                    id      = $id
                                    role    = $role
                                    name    = $name
                                    enabled = [bool]$c.IsEnabled
                                    bounds  = $b
                                }
                                if ($autoId -ne '') { $item.auto_id = $autoId }
                                if ($null -ne $valStr -and $valStr -ne '') { $item.value = $valStr }
                                if ($null -ne $toggleStr) { $item.toggle = $toggleStr }
                                if ($null -ne $selBool) { $item.selected = $true }
                                $elems.Add($item)
                            }
                        }
                    }
                }
            } catch {}
        }

        if ($depth -lt $maxDepth) {
            try {
                $child = $walker.GetFirstChild($el)
                while ($null -ne $child) {
                    $queue.Enqueue(@{ el = $child; depth = ($depth + 1) })
                    $child = $walker.GetNextSibling($child)
                }
            } catch {}
        }
    }

    $focusedSummary = $null
    try {
        $f = [System.Windows.Automation.AutomationElement]::FocusedElement
        if ($null -ne $f) {
            $fc = $f.Current
            $focusedSummary = [ordered]@{
                role = ($fc.ControlType.ProgrammaticName -replace '^ControlType\.', '')
                name = (Trunc-Str $fc.Name 80)
                auto_id = (Trunc-Str $fc.AutomationId 60)
            }
        }
    } catch {}

    return [ordered]@{
        ok = $true
        window = [ordered]@{
            hwnd    = $hwndInt
            pid     = $winCur.ProcessId
            process = $proc
            title   = (Trunc-Str $winCur.Name 160)
            bounds  = $winBounds
        }
        focused  = $focusedSummary
        count    = $elems.Count
        visited  = $visited
        elements = $elems.ToArray()
    }
}

function Find-TargetElement([object]$hwndArg, [string]$target) {
    $t = if ($null -eq $target) { '' } else { $target.Trim() }
    if ($t -match '^\d+$') {
        if (-not $script:UiRefs.ContainsKey($t)) {
            throw "elemen id='$t' tidak ada di snapshot terakhir (panggil ui_inspect dulu)"
        }
        $el = $script:UiRefs[$t]
        try {
            $null = $el.Current.ProcessId
            return $el
        } catch {
            throw "elemen id='$t' sudah kedaluwarsa (UI berubah; panggil ui_inspect lagi)"
        }
    }

    $winEl = Find-WindowElement $hwndArg ''
    $walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker
    $queue = New-Object System.Collections.Generic.Queue[object]
    $queue.Enqueue(@{ el = $winEl; depth = 0 })

    $mode = 'any'
    $needle = $t
    if ($t -match '^(?i)auto_id:(.+)$') {
        $mode = 'auto_id'
        $needle = $Matches[1].Trim()
    } elseif ($t -match '^(?i)name:(.+)$') {
        $mode = 'name'
        $needle = $Matches[1].Trim()
    }
    if ($needle -eq '') { throw "parameter 'target' kosong" }
    $needleLow = $needle.ToLowerInvariant()

    $visited = 0
    while ($queue.Count -gt 0 -and $visited -lt 900) {
        $node = $queue.Dequeue()
        $el = $node.el
        $depth = [int]$node.depth
        $visited++
        if ($depth -gt 0) {
            try {
                $c = $el.Current
                $nm = if ($null -ne $c.Name) { $c.Name.ToLowerInvariant() } else { '' }
                $aid = if ($null -ne $c.AutomationId) { $c.AutomationId.ToLowerInvariant() } else { '' }
                $hit = switch ($mode) {
                    'auto_id' { $aid -eq $needleLow -or $aid.Contains($needleLow) }
                    'name'    { $nm -eq $needleLow -or $nm.Contains($needleLow) }
                    default   { $aid -eq $needleLow -or $nm -eq $needleLow -or $nm.Contains($needleLow) -or $aid.Contains($needleLow) }
                }
                if ($hit -and -not $c.IsOffscreen) {
                    return $el
                }
            } catch {}
        }
        if ($depth -lt 10) {
            try {
                $child = $walker.GetFirstChild($el)
                while ($null -ne $child) {
                    $queue.Enqueue(@{ el = $child; depth = ($depth + 1) })
                    $child = $walker.GetNextSibling($child)
                }
            } catch {}
        }
    }
    throw "elemen UI dengan target '$target' tidak ditemukan"
}

function Invoke-UiaFallback($el) {
    $p = $null
    if ($el.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern, [ref]$p)) {
        $p.Invoke(); return 'invoke'
    }
    if ($el.TryGetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern, [ref]$p)) {
        $p.Toggle(); return 'toggle'
    }
    if ($el.TryGetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern, [ref]$p)) {
        $p.Select(); return 'select'
    }
    if ($el.TryGetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern, [ref]$p)) {
        $st = $p.Current.ExpandCollapseState
        if ($st -eq [System.Windows.Automation.ExpandCollapseState]::Collapsed) { $p.Expand() } else { $p.Collapse() }
        return 'expand_collapse'
    }
    return ''
}

function Focus-OwningWindow($el, [object]$hwndFallback) {
    try {
        $cur = $el.Current
        if ($cur.NativeWindowHandle -ne 0) {
            [void][AnvilWin32]::FocusHwnd([IntPtr][int64]$cur.NativeWindowHandle)
            return
        }
        $walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker
        $p = $walker.GetParent($el)
        while ($null -ne $p) {
            $pc = $p.Current
            if ($pc.NativeWindowHandle -ne 0) {
                [void][AnvilWin32]::FocusHwnd([IntPtr][int64]$pc.NativeWindowHandle)
                return
            }
            $p = $walker.GetParent($p)
        }
    } catch {}
    if ($null -ne $hwndFallback -and [int64]$hwndFallback -ne 0) {
        [void][AnvilWin32]::FocusHwnd([IntPtr][int64]$hwndFallback)
    }
}

$script:VkMap = @{
    'enter' = @(0x0D, $false); 'return' = @(0x0D, $false)
    'esc' = @(0x1B, $false); 'escape' = @(0x1B, $false)
    'tab' = @(0x09, $false); 'space' = @(0x20, $false)
    'backspace' = @(0x08, $false); 'bs' = @(0x08, $false)
    'delete' = @(0x2E, $true); 'del' = @(0x2E, $true)
    'insert' = @(0x2D, $true); 'ins' = @(0x2D, $true)
    'home' = @(0x24, $true); 'end' = @(0x23, $true)
    'pageup' = @(0x21, $true); 'pgup' = @(0x21, $true)
    'pagedown' = @(0x22, $true); 'pgdn' = @(0x22, $true)
    'up' = @(0x26, $true); 'arrowup' = @(0x26, $true)
    'down' = @(0x28, $true); 'arrowdown' = @(0x28, $true)
    'left' = @(0x25, $true); 'arrowleft' = @(0x25, $true)
    'right' = @(0x27, $true); 'arrowright' = @(0x27, $true)
    'printscreen' = @(0x2C, $true); 'prtsc' = @(0x2C, $true)
}
for ($f = 1; $f -le 12; $f++) { $script:VkMap["f$f"] = @((0x6F + $f), $false) }
for ($d = 0; $d -le 9; $d++)  { $script:VkMap["$d"]  = @((0x30 + $d), $false) }
foreach ($c in [char[]](65..90)) { $script:VkMap["$c".ToLowerInvariant()] = @([int]$c, $false) }

function Send-Hotkey([string]$combo) {
    if ([string]::IsNullOrWhiteSpace($combo)) { throw "parameter 'keys' atau 'text' kosong untuk hotkey" }
    $parts = $combo -split '\+' | ForEach-Object { $_.Trim().ToLowerInvariant() } | Where-Object { $_ -ne '' }
    if ($parts.Count -eq 0) { throw "kombinasi tombol '$combo' tidak valid" }

    $mods = New-Object System.Collections.Generic.List[object]
    $mainKey = $null
    foreach ($p in $parts) {
        switch ($p) {
            { $_ -in @('ctrl','control','lctrl') } { $mods.Add(@(0x11, $false)); break }
            { $_ -in @('alt','menu','lalt') }     { $mods.Add(@(0x12, $false)); break }
            { $_ -in @('shift','lshift') }        { $mods.Add(@(0x10, $false)); break }
            { $_ -in @('win','lwin','super','meta') } { $mods.Add(@(0x5B, $true)); break }
            default {
                if ($null -ne $mainKey) { throw "terlalu banyak tombol non-modifier di '$combo'" }
                if (-not $script:VkMap.ContainsKey($p)) { throw "tombol '$p' tidak dikenal dalam '$combo'" }
                $mainKey = $script:VkMap[$p]
            }
        }
    }

    foreach ($m in $mods) { [AnvilWin32]::SendVk([uint16]$m[0], [bool]$m[1], $false) }
    if ($null -ne $mainKey) {
        [AnvilWin32]::SendVk([uint16]$mainKey[0], [bool]$mainKey[1], $false)
        [AnvilWin32]::SendVk([uint16]$mainKey[0], [bool]$mainKey[1], $true)
    }
    for ($i = $mods.Count - 1; $i -ge 0; $i--) {
        $m = $mods[$i]
        [AnvilWin32]::SendVk([uint16]$m[0], [bool]$m[1], $true)
    }
}

function Do-Clipboard([object]$textArg, [int]$maxChars) {
    if ($null -ne $textArg) {
        $s = [string]$textArg
        for ($r = 0; $r -lt 4; $r++) {
            try {
                if ($s -eq '') { [System.Windows.Forms.Clipboard]::Clear() }
                else { [System.Windows.Forms.Clipboard]::SetText($s) }
                return [ordered]@{ ok = $true; set = $true; len = $s.Length }
            } catch {
                if ($r -eq 3) { throw }
                Start-Sleep -Milliseconds 25
            }
        }
    }

    $clip = ''
    for ($r = 0; $r -lt 4; $r++) {
        try {
            if ([System.Windows.Forms.Clipboard]::ContainsText()) {
                $clip = [System.Windows.Forms.Clipboard]::GetText()
            }
            break
        } catch {
            if ($r -eq 3) { throw }
            Start-Sleep -Milliseconds 25
        }
    }
    $total = $clip.Length
    $truncated = $false
    if ($total -gt $maxChars) {
        $clip = $clip.Substring(0, $maxChars)
        $truncated = $true
    }
    return [ordered]@{ ok = $true; text = $clip; len = $total; truncated = $truncated }
}

function Do-Screenshot($req) {
    $tgt = if ([string]::IsNullOrWhiteSpace($req.target)) { '' } else { $req.target.Trim() }
    $tl = $tgt.ToLowerInvariant()
    $isScreen = ($tl -eq 'screen' -or $tl -eq 'full')
    $isElemTarget = (-not $isScreen) -and ($tgt -match '^\d+$' -or $tgt -match '^(?i)(auto_id|name):')

    $x = 0; $y = 0; $w = 0; $h = 0; $desc = ''
    if ($isScreen) {
        $vs = [System.Windows.Forms.SystemInformation]::VirtualScreen
        $x = $vs.X; $y = $vs.Y; $w = $vs.Width; $h = $vs.Height
        $desc = 'screen'
    } elseif ($isElemTarget) {
        $el = Find-TargetElement $req.hwnd $tgt
        Focus-OwningWindow $el $req.hwnd
        Start-Sleep -Milliseconds 60
        $b = Safe-Bounds $el.Current.BoundingRectangle
        if ($null -eq $b) { throw "elemen '$tgt' tidak memiliki area layar terlihat untuk screenshot" }
        $x = $b.x; $y = $b.y; $w = $b.w; $h = $b.h
        $role = $el.Current.ControlType.ProgrammaticName -replace '^ControlType\.', ''
        $nm = Trunc-Str $el.Current.Name 60
        $desc = if ($nm -ne '') { "${role}:$nm" } else { "$role#$tgt" }
    } else {
        $winEl = Find-WindowElement $req.hwnd $tgt
        $hwndPtr = [IntPtr][int64]$winEl.Current.NativeWindowHandle
        $rect = New-Object AnvilWin32+RECT
        if (-not [AnvilWin32]::GetWindowRect($hwndPtr, [ref]$rect)) {
            throw "gagal membaca ukuran jendela untuk screenshot"
        }
        $x = $rect.Left; $y = $rect.Top
        $w = $rect.Right - $rect.Left; $h = $rect.Bottom - $rect.Top
        if ($w -le 0 -or $h -le 0) { throw "jendela tidak terlihat atau sedang diminimize" }
        $desc = Trunc-Str $winEl.Current.Name 80
    }

    $outPath = if (-not [string]::IsNullOrWhiteSpace($req.text)) {
        $req.text.Trim()
    } else {
        $script:ShotSeq++
        [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), "anvil_gui_${PID}_$($script:ShotSeq).png")
    }
    $parent = [System.IO.Path]::GetDirectoryName($outPath)
    if (-not [string]::IsNullOrEmpty($parent)) {
        [void][System.IO.Directory]::CreateDirectory($parent)
    }

    $bmp = New-Object System.Drawing.Bitmap($w, $h)
    $gfx = [System.Drawing.Graphics]::FromImage($bmp)
    try {
        $gfx.CopyFromScreen($x, $y, 0, 0, (New-Object System.Drawing.Size($w, $h)))
        $bmp.Save($outPath, [System.Drawing.Imaging.ImageFormat]::Png)
    } finally {
        $gfx.Dispose()
        $bmp.Dispose()
    }
    $size = ([System.IO.FileInfo]::new($outPath)).Length
    return [ordered]@{
        ok     = $true
        path   = $outPath
        format = 'png'
        bytes  = $size
        width  = $w
        height = $h
        target = $desc
    }
}

function Do-Act($req) {
    $act = ([string]$req.action).Trim().ToLowerInvariant()
    switch ($act) {
        'focus' {
            $winEl = Find-WindowElement $req.hwnd $req.target
            $ptr = [IntPtr][int64]$winEl.Current.NativeWindowHandle
            $focused = [AnvilWin32]::FocusHwnd($ptr)
            Start-Sleep -Milliseconds 80
            return [ordered]@{ ok = $true; action = 'focus'; hwnd = [int64]$ptr; title = (Trunc-Str $winEl.Current.Name 160); focused = $focused }
        }
        'minimize' {
            $winEl = Find-WindowElement $req.hwnd $req.target
            $ptr = [IntPtr][int64]$winEl.Current.NativeWindowHandle
            [void][AnvilWin32]::ShowWindow($ptr, 6)
            return [ordered]@{ ok = $true; action = 'minimize'; hwnd = [int64]$ptr }
        }
        'maximize' {
            $winEl = Find-WindowElement $req.hwnd $req.target
            $ptr = [IntPtr][int64]$winEl.Current.NativeWindowHandle
            [void][AnvilWin32]::ShowWindow($ptr, 3)
            return [ordered]@{ ok = $true; action = 'maximize'; hwnd = [int64]$ptr }
        }
        'restore' {
            $winEl = Find-WindowElement $req.hwnd $req.target
            $ptr = [IntPtr][int64]$winEl.Current.NativeWindowHandle
            [void][AnvilWin32]::ShowWindow($ptr, 9)
            return [ordered]@{ ok = $true; action = 'restore'; hwnd = [int64]$ptr }
        }
        'close_window' {
            $winEl = Find-WindowElement $req.hwnd $req.target
            $ptr = [IntPtr][int64]$winEl.Current.NativeWindowHandle
            $wp = $null
            if ($winEl.TryGetCurrentPattern([System.Windows.Automation.WindowPattern]::Pattern, [ref]$wp)) {
                $wp.Close()
            } else {
                [void][AnvilWin32]::PostMessage($ptr, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
            }
            return [ordered]@{ ok = $true; action = 'close_window'; hwnd = [int64]$ptr }
        }
        'launch' {
            $app = if (-not [string]::IsNullOrWhiteSpace($req.target)) { $req.target.Trim() }
                   elseif (-not [string]::IsNullOrWhiteSpace($req.text)) { $req.text.Trim() }
                   else { throw "parameter 'target' atau 'text' (nama aplikasi/path) wajib diisi untuk launch" }
            $p = Start-Process -FilePath $app -PassThru
            $wait = if ($null -ne $req.wait_ms) { [Math]::Max(0, [Math]::Min(10000, [int]$req.wait_ms)) } else { 800 }
            if ($wait -gt 0) { Start-Sleep -Milliseconds $wait }
            $launchPid = if ($null -ne $p) { $p.Id } else { $null }
            return [ordered]@{ ok = $true; action = 'launch'; target = $app; pid = $launchPid }
        }
        { $_ -in @('click', 'double_click', 'right_click') } {
            $kind = switch ($act) { 'double_click' { 'double' } 'right_click' { 'right' } default { 'left' } }
            if ($null -ne $req.x -and $null -ne $req.y) {
                if ($null -ne $req.hwnd -and [int64]$req.hwnd -ne 0) {
                    [void][AnvilWin32]::FocusHwnd([IntPtr][int64]$req.hwnd)
                    Start-Sleep -Milliseconds 40
                }
                [AnvilWin32]::MouseClick([int]$req.x, [int]$req.y, $kind)
                return [ordered]@{ ok = $true; action = $act; x = [int]$req.x; y = [int]$req.y }
            }
            if ([string]::IsNullOrWhiteSpace($req.target)) {
                throw "berikan 'target' (id/name/auto_id elemen) atau koordinat 'x' dan 'y'"
            }
            $el = Find-TargetElement $req.hwnd $req.target
            Focus-OwningWindow $el $req.hwnd
            Start-Sleep -Milliseconds 50
            $b = Safe-Bounds $el.Current.BoundingRectangle
            if ($null -ne $b) {
                $cx = [int]($b.x + ($b.w / 2))
                $cy = [int]($b.y + ($b.h / 2))
                [AnvilWin32]::MouseClick($cx, $cy, $kind)
                return [ordered]@{ ok = $true; action = $act; x = $cx; y = $cy; name = (Trunc-Str $el.Current.Name 80) }
            }
            if ($act -eq 'click') {
                $used = Invoke-UiaFallback $el
                if ($used -ne '') {
                    return [ordered]@{ ok = $true; action = $act; pattern = $used; name = (Trunc-Str $el.Current.Name 80) }
                }
            }
            throw "elemen '$($req.target)' tidak memiliki area layar terlihat dan tidak mendukung pola $act"
        }
        'type' {
            $txt = [string]$req.text
            if ($null -eq $req.text) { throw "parameter 'text' wajib diisi untuk action='type'" }
            $targetEl = $null
            if (-not [string]::IsNullOrWhiteSpace($req.target)) {
                $targetEl = Find-TargetElement $req.hwnd $req.target
                Focus-OwningWindow $targetEl $req.hwnd
                Start-Sleep -Milliseconds 50
                $b = Safe-Bounds $targetEl.Current.BoundingRectangle
                if ($null -ne $b) {
                    $cx = [int]($b.x + ($b.w / 2))
                    $cy = [int]($b.y + ($b.h / 2))
                    [AnvilWin32]::MouseClick($cx, $cy, 'left')
                    Start-Sleep -Milliseconds 50
                } else {
                    try { $targetEl.SetFocus() } catch {}
                }
            } elseif ($null -ne $req.x -and $null -ne $req.y) {
                [AnvilWin32]::MouseClick([int]$req.x, [int]$req.y, 'left')
                Start-Sleep -Milliseconds 50
            } elseif ($null -ne $req.hwnd -and [int64]$req.hwnd -ne 0) {
                [void][AnvilWin32]::FocusHwnd([IntPtr][int64]$req.hwnd)
                Start-Sleep -Milliseconds 50
            }
            if ($req.clear -eq $true) {
                $clearedByUia = $false
                if ($null -ne $targetEl) {
                    try {
                        $vp = $null
                        if ($targetEl.TryGetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern, [ref]$vp) -and -not $vp.Current.IsReadOnly) {
                            $vp.SetValue('')
                            $clearedByUia = ($vp.Current.Value -eq '')
                        }
                    } catch {}
                }
                if (-not $clearedByUia) {
                    Send-Hotkey 'Ctrl+A'
                    Start-Sleep -Milliseconds 25
                    Send-Hotkey 'Backspace'
                    Start-Sleep -Milliseconds 25
                }
            }
            [AnvilWin32]::SendUnicodeString($txt)
            if ($req.submit -eq $true) {
                Start-Sleep -Milliseconds 25
                Send-Hotkey 'Enter'
            }
            return [ordered]@{ ok = $true; action = 'type'; len = $txt.Length; submit = [bool]$req.submit }
        }
        { $_ -in @('hotkey', 'press_key') } {
            $combo = if (-not [string]::IsNullOrWhiteSpace($req.keys)) { $req.keys }
                     elseif (-not [string]::IsNullOrWhiteSpace($req.text)) { $req.text }
                     else { $req.target }
            if ($null -ne $req.hwnd -and [int64]$req.hwnd -ne 0) {
                [void][AnvilWin32]::FocusHwnd([IntPtr][int64]$req.hwnd)
                Start-Sleep -Milliseconds 50
            }
            Send-Hotkey $combo
            return [ordered]@{ ok = $true; action = $act; keys = $combo }
        }
        'scroll' {
            $dir = if (-not [string]::IsNullOrWhiteSpace($req.direction)) { $req.direction.Trim().ToLowerInvariant() } else { 'down' }
            $notches = if ($null -ne $req.wait_ms) { [Math]::Max(1, [Math]::Min(30, [int]$req.wait_ms)) } else { 3 }
            if ($null -ne $req.x -and $null -ne $req.y) {
                [void][AnvilWin32]::SetCursorPos([int]$req.x, [int]$req.y)
                Start-Sleep -Milliseconds 15
            } elseif (-not [string]::IsNullOrWhiteSpace($req.target)) {
                $el = Find-TargetElement $req.hwnd $req.target
                $b = Safe-Bounds $el.Current.BoundingRectangle
                if ($null -ne $b) {
                    [void][AnvilWin32]::SetCursorPos([int]($b.x + $b.w / 2), [int]($b.y + $b.h / 2))
                    Start-Sleep -Milliseconds 15
                }
            }
            $horiz = ($dir -eq 'left' -or $dir -eq 'right')
            $sign = switch ($dir) { 'up' { 1 } 'right' { 1 } 'left' { -1 } default { -1 } }
            [AnvilWin32]::MouseScroll($sign * 120 * $notches, $horiz)
            return [ordered]@{ ok = $true; action = 'scroll'; direction = $dir; notches = $notches }
        }
        'clipboard' {
            $maxC = if ($null -ne $req.max_chars) { [Math]::Max(500, [Math]::Min(100000, [int]$req.max_chars)) } else { 12000 }
            return Do-Clipboard $req.text $maxC
        }
        'screenshot' {
            return Do-Screenshot $req
        }
        'wait' {
            $ms = if ($null -ne $req.wait_ms) { [Math]::Max(0, [Math]::Min(15000, [int]$req.wait_ms)) } else { 500 }
            Start-Sleep -Milliseconds $ms
            return [ordered]@{ ok = $true; action = 'wait'; waited_ms = $ms }
        }
        default {
            throw "action '$act' tidak dikenal"
        }
    }
}

$stdoutWriter = New-Object System.IO.StreamWriter([Console]::OpenStandardOutput(), $utf8NoBom)
$stdoutWriter.AutoFlush = $true

while ($true) {
    $line = [Console]::In.ReadLine()
    if ($null -eq $line) { break }
    if ([string]::IsNullOrWhiteSpace($line)) { continue }

    $resp = try {
        $req = $line | ConvertFrom-Json
        switch ([string]$req.cmd) {
            'ping'    { [ordered]@{ ok = $true; pong = $true } }
            'windows' { List-TopWindows ([string]$req.filter) ([bool]$req.include_empty) }
            'inspect' { Inspect-Window $req }
            'act'     { Do-Act $req }
            default   { [ordered]@{ ok = $false; error = "cmd '$($req.cmd)' tidak dikenal" } }
        }
    } catch {
        [ordered]@{ ok = $false; error = $_.Exception.Message }
    }

    $json = $resp | ConvertTo-Json -Compress -Depth 8
    $stdoutWriter.WriteLine($json)
}
