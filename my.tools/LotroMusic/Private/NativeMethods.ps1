<#
.SYNOPSIS
    Load the Win32 helpers (window focus, SendInput, idle time) once per session.

.NOTES
    LOTRO reads keys through DirectInput (lotro.keymap uses DIK_* codes), so
    keys are sent as hardware scan codes. Unicode (VK_PACKET) input is kept
    as an alternative text mode for the e2e tests to compare.
#>
function Initialize-LotroNative {
    [CmdletBinding()]
    param ()

    $loaded = 'LotroMusic.Native' -as [type]
    if ($loaded) {
        # A compiled type cannot be replaced in a running session.
        if (-not $loaded.GetMethod('IsKeyDown')) { throw 'This PowerShell window has an older copy of the LotroMusic key helpers loaded. Open a new PowerShell window and import the module again.' }
        return
    }

    Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Threading;

namespace LotroMusic
{
    public static class Native
    {
        [StructLayout(LayoutKind.Sequential)]
        struct KEYBDINPUT { public ushort wVk; public ushort wScan; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }

        [StructLayout(LayoutKind.Sequential)]
        struct MOUSEINPUT { public int dx; public int dy; public uint mouseData; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }

        [StructLayout(LayoutKind.Explicit)]
        struct InputUnion { [FieldOffset(0)] public KEYBDINPUT ki; [FieldOffset(0)] public MOUSEINPUT mi; }

        [StructLayout(LayoutKind.Sequential)]
        struct INPUT { public uint type; public InputUnion U; }

        [StructLayout(LayoutKind.Sequential)]
        struct LASTINPUTINFO { public uint cbSize; public uint dwTime; }

        const uint INPUT_KEYBOARD = 1;
        const uint KEYEVENTF_EXTENDEDKEY = 0x1;
        const uint KEYEVENTF_KEYUP = 0x2;
        const uint KEYEVENTF_UNICODE = 0x4;
        const uint KEYEVENTF_SCANCODE = 0x8;

        public const ushort ScanEnter = 0x1C;
        public const ushort ScanEscape = 0x01;
        public const ushort ScanLeftShift = 0x2A;
        public const ushort ScanLeftCtrl = 0x1D;

        [DllImport("user32.dll", SetLastError = true)] static extern uint SendInput(uint n, INPUT[] inputs, int size);
        [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
        [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
        [DllImport("user32.dll")] static extern bool BringWindowToTop(IntPtr h);
        [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int cmd);
        [DllImport("user32.dll")] static extern bool IsIconic(IntPtr h);
        [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
        [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
        [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
        [DllImport("kernel32.dll")] static extern uint GetTickCount();
        [DllImport("user32.dll")] static extern bool AttachThreadInput(uint a, uint b, bool attach);
        [DllImport("user32.dll")] static extern bool GetLastInputInfo(ref LASTINPUTINFO li);
        [DllImport("user32.dll")] static extern short GetAsyncKeyState(int vk);
        [DllImport("user32.dll")] static extern void SwitchToThisWindow(IntPtr h, bool altTab);
        [DllImport("user32.dll")] static extern short VkKeyScan(char ch);
        [DllImport("user32.dll")] static extern uint MapVirtualKey(uint code, uint mapType);

        static INPUT Key(ushort vk, ushort scan, uint flags)
        {
            INPUT i = new INPUT();
            i.type = INPUT_KEYBOARD;
            i.U.ki.wVk = vk;
            i.U.ki.wScan = scan;
            i.U.ki.dwFlags = flags;
            return i;
        }

        static bool Send(params INPUT[] inputs)
        {
            return SendInput((uint)inputs.Length, inputs, Marshal.SizeOf(typeof(INPUT))) == inputs.Length;
        }

        public static bool IsMinimized(IntPtr h)
        {
            return IsIconic(h);
        }

        public static uint WindowProcessId(IntPtr h)
        {
            uint pid;
            GetWindowThreadProcessId(h, out pid);
            return pid;
        }

        public static uint IdleMilliseconds()
        {
            LASTINPUTINFO li = new LASTINPUTINFO();
            li.cbSize = (uint)Marshal.SizeOf(typeof(LASTINPUTINFO));
            if (!GetLastInputInfo(ref li)) return 0;
            // dwTime is on the GetTickCount clock, which keeps counting through sleep.
            // Not Environment.TickCount: on .NET Core it stops during sleep, so after
            // the PC has slept the difference is off by the whole time asleep.
            return unchecked(GetTickCount() - li.dwTime);
        }

        // True while any keyboard key is held down (mouse buttons, VK 1-6, are
        // not counted). GetLastInputInfo cannot tell keys from mouse moves.
        public static bool AnyKeyDown()
        {
            for (int vk = 0x08; vk <= 0xFE; vk++)
            {
                if ((GetAsyncKeyState(vk) & 0x8000) != 0) return true;
            }
            return false;
        }

        public static bool IsKeyDown(int vk)
        {
            return (GetAsyncKeyState(vk) & 0x8000) != 0;
        }

        // Virtual-key codes held down right now (for error messages).
        public static int[] HeldKeys()
        {
            var held = new System.Collections.Generic.List<int>();
            for (int vk = 0x08; vk <= 0xFE; vk++)
            {
                if ((GetAsyncKeyState(vk) & 0x8000) != 0) held.Add(vk);
            }
            return held.ToArray();
        }

        public static bool KeyVk(ushort vk, bool up)
        {
            return Send(Key(vk, 0, up ? KEYEVENTF_KEYUP : 0));
        }

        public static bool KeyScan(ushort scan, bool up)
        {
            return Send(Key(0, scan, KEYEVENTF_SCANCODE | (up ? KEYEVENTF_KEYUP : 0)));
        }

        public static bool TapScan(ushort scan, int holdMs)
        {
            if (!KeyScan(scan, false)) return false;
            Thread.Sleep(holdMs);
            return KeyScan(scan, true);
        }

        public static ushort ScanForVk(byte vk)
        {
            return (ushort)MapVirtualKey(vk, 0);
        }

        // Bring a window to the front. Windows only lets the foreground
        // thread do this, so attach to that thread's input first; if that is
        // not enough, tap Alt (the documented unlock) and try again.
        public static bool ForceForeground(IntPtr h, int timeoutMs)
        {
            if (h == IntPtr.Zero || !IsWindow(h)) return false;
            if (GetForegroundWindow() == h) return true;
            if (IsIconic(h)) ShowWindow(h, 9);

            // 1: attach to the foreground thread; 2: also tap Alt (lifts the
            // foreground lock); 3: SwitchToThisWindow, as Alt+Tab does.
            for (int attempt = 0; attempt < 3; attempt++)
            {
                IntPtr fg = GetForegroundWindow();
                uint ignored;
                uint fgThread = GetWindowThreadProcessId(fg, out ignored);
                uint me = GetCurrentThreadId();
                bool attached = fgThread != 0 && fgThread != me && AttachThreadInput(me, fgThread, true);
                if (attempt >= 1) { KeyVk(0x12, false); KeyVk(0x12, true); }
                if (attempt == 2) SwitchToThisWindow(h, true);
                BringWindowToTop(h);
                SetForegroundWindow(h);
                if (attached) AttachThreadInput(me, fgThread, false);

                int waited = 0;
                while (GetForegroundWindow() != h && waited < timeoutMs / 2) { Thread.Sleep(20); waited += 20; }
                if (GetForegroundWindow() == h) return true;
            }
            return false;
        }

        // Type text into the foreground window, checking before every
        // character that it is still the target. Returns the number of
        // characters typed; fewer than text.Length means focus moved away.
        public static int TypeText(IntPtr target, string text, bool unicode, int keyDelayMs)
        {
            for (int i = 0; i < text.Length; i++)
            {
                if (GetForegroundWindow() != target) return i;
                char c = text[i];
                if (unicode)
                {
                    Send(Key(0, c, KEYEVENTF_UNICODE));
                    Send(Key(0, c, KEYEVENTF_UNICODE | KEYEVENTF_KEYUP));
                }
                else
                {
                    short r = VkKeyScan(c);
                    if (r == -1) throw new ArgumentException("No key on this keyboard layout types the character '" + c + "'.");
                    byte vk = (byte)(r & 0xFF);
                    byte mods = (byte)((r >> 8) & 0xFF);
                    if ((mods & 6) != 0) throw new ArgumentException("The character '" + c + "' needs Ctrl or Alt; use the Unicode or Paste text mode.");
                    ushort scan = ScanForVk(vk);
                    bool shift = (mods & 1) != 0;
                    if (shift) KeyScan(ScanLeftShift, false);
                    KeyScan(scan, false);
                    Thread.Sleep(Math.Max(1, keyDelayMs / 2));
                    KeyScan(scan, true);
                    if (shift) KeyScan(ScanLeftShift, true);
                }
                Thread.Sleep(keyDelayMs);
            }
            return text.Length;
        }

        public static bool PasteChord(int holdMs)
        {
            ushort v = ScanForVk(0x56);
            bool ok = KeyScan(ScanLeftCtrl, false);
            ok &= TapScan(v, holdMs);
            ok &= KeyScan(ScanLeftCtrl, true);
            return ok;
        }

        // Press modifiers, tap the key, release the modifiers (always, in
        // reverse order) so a failure never leaves Ctrl held down.
        public static bool Chord(ushort[] modifiers, ushort scan, int holdMs)
        {
            bool ok = true;
            int down = 0;
            try
            {
                foreach (ushort m in modifiers) { ok &= KeyScan(m, false); down++; Thread.Sleep(15); }
                ok &= TapScan(scan, holdMs);
            }
            finally
            {
                for (int i = down - 1; i >= 0; i--) { KeyScan(modifiers[i], true); }
            }
            return ok;
        }
    }
}
'@
}
