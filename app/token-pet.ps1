#Requires -Version 5.1
param(
    [string]$Pet = "",
    [double]$Scale = 0,
    [string]$Sound = "",
    [string]$ShowUsage = "",
    [string]$Accessory = "",
    [string]$Walk = "",
    [string]$Physics = "",
    [string]$HideHud = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

# --- Single-instance & paths ---
$DataDir = Join-Path $env:USERPROFILE ".gemini\antigravity\plugin_data\token-pet"
if (-not (Test-Path $DataDir)) {
    New-Item -ItemType Directory -Path $DataDir -Force | Out-Null
}
$StateFile   = Join-Path $DataDir "state.json"
$CommandFile = Join-Path $DataDir "command.json"
$PidFile     = Join-Path $DataDir "pet.pid"
$ConnFile    = Join-Path $DataDir "conn.json"
$BrainDir    = Join-Path $env:USERPROFILE ".gemini\antigravity\brain"

$LsAddress   = $env:ANTIGRAVITY_LS_ADDRESS
$CsrfToken   = $env:ANTIGRAVITY_CSRF_TOKEN
if (-not $LsAddress -and (Test-Path $ConnFile)) {
    try {
        $conn = Get-Content $ConnFile -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($conn.lsAddress) { $LsAddress = [string]$conn.lsAddress }
        if ($conn.csrfToken) { $CsrfToken = [string]$conn.csrfToken }
    } catch { }
}

# Prevent duplicate instances
$createdNew = $false
$script:Mutex = New-Object System.Threading.Mutex($true, "Global\AntigravityTokenPetMutex", [ref]$createdNew)
if (-not $createdNew) {
    $cmd = @{}
    if ($Pet) { $cmd["pet"] = $Pet.ToLower() }
    if ($Scale -gt 0) { $cmd["scale"] = $Scale }
    if ($Sound -ne "") { $cmd["sound"] = ($Sound -eq "true" -or $Sound -eq "1" -or $Sound -eq "on") }
    if ($ShowUsage -ne "") { $cmd["showUsage"] = ($ShowUsage -eq "true" -or $ShowUsage -eq "1" -or $ShowUsage -eq "on") }
    if ($Accessory) { $cmd["accessory"] = $Accessory.ToLower() }
    if ($Walk -ne "") { $cmd["walk"] = ($Walk -eq "true" -or $Walk -eq "1" -or $Walk -eq "on") }
    if ($Physics -ne "") { $cmd["physics"] = ($Physics -eq "true" -or $Physics -eq "1" -or $Physics -eq "on") }
    if ($HideHud -ne "") { $cmd["hideHud"] = ($HideHud -eq "true" -or $HideHud -eq "1" -or $HideHud -eq "on") }
    if ($cmd.Count -gt 0) {
        $cmd["ts"] = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
        ($cmd | ConvertTo-Json -Compress) | Set-Content -Path $CommandFile -Encoding UTF8
    }
    exit 0
}

$PID | Set-Content -Path $PidFile -Encoding ASCII

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName System.Xaml
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# --- High-FPS Native C# Engine: Sound + 60-144Hz Physics/Anim + Async Quota Poller ---
$refs = @(
    "System.dll",
    "System.Core.dll",
    "System.Drawing.dll",
    "System.Windows.Forms.dll",
    "System.Xaml.dll",
    ([System.Windows.Window].Assembly.Location),
    ([System.Windows.Media.CompositionTarget].Assembly.Location),
    ([System.Windows.DependencyObject].Assembly.Location)
)

Add-Type -ReferencedAssemblies $refs -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Media;
using System.Net;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Shapes;

public static class PetSoundEngine
{
    private static byte[] BuildWav(Func<double, double, double> waveFn, double durationSec, double volume)
    {
        int sampleRate = 22050;
        int numSamples = (int)(sampleRate * durationSec);
        int byteRate = sampleRate * 2;
        int dataSize = numSamples * 2;

        using (var ms = new MemoryStream(44 + dataSize))
        using (var bw = new BinaryWriter(ms))
        {
            bw.Write(new char[] { 'R', 'I', 'F', 'F' });
            bw.Write(36 + dataSize);
            bw.Write(new char[] { 'W', 'A', 'V', 'E' });
            bw.Write(new char[] { 'f', 'm', 't', ' ' });
            bw.Write(16);
            bw.Write((short)1);
            bw.Write((short)1);
            bw.Write(sampleRate);
            bw.Write(byteRate);
            bw.Write((short)2);
            bw.Write((short)16);
            bw.Write(new char[] { 'd', 'a', 't', 'a' });
            bw.Write(dataSize);

            for (int i = 0; i < numSamples; i++)
            {
                double t = (double)i / sampleRate;
                double progress = (double)i / numSamples;
                double env = 1.0;
                if (progress < 0.06) env = progress / 0.06;
                else if (progress > 0.72) env = Math.Max(0.0, (1.0 - progress) / 0.28);

                double sample = waveFn(t, progress) * env * volume;
                if (sample > 1.0) sample = 1.0;
                if (sample < -1.0) sample = -1.0;
                bw.Write((short)(sample * 32760));
            }
            return ms.ToArray();
        }
    }

    private static void PlayBytes(byte[] wav)
    {
        Task.Run(() =>
        {
            try
            {
                using (var ms = new MemoryStream(wav))
                using (var player = new SoundPlayer(ms))
                {
                    player.PlaySync();
                }
            }
            catch { }
        });
    }

    public static void Play(string kind)
    {
        byte[] wav = null;
        switch (kind)
        {
            case "gato":
                wav = BuildWav((t, p) => {
                    double freq = (p < 0.35) ? (520.0 + 320.0 * (p / 0.35)) : (840.0 - 340.0 * ((p - 0.35) / 0.65));
                    double phase = 2.0 * Math.PI * freq * t;
                    return 0.75 * Math.Sin(phase) + 0.25 * Math.Sin(2.0 * phase);
                }, 0.28, 0.26);
                break;

            case "robot":
                wav = BuildWav((t, p) => {
                    double freq = p < 0.33 ? 660.0 : (p < 0.66 ? 880.0 : 1174.6);
                    double s = Math.Sin(2.0 * Math.PI * freq * t);
                    return (s >= 0 ? 0.55 : -0.55) * 0.45 + 0.55 * s;
                }, 0.24, 0.20);
                break;

            case "fantasma":
                wav = BuildWav((t, p) => {
                    double vibrato = 32.0 * Math.Sin(2.0 * Math.PI * 13.0 * t);
                    double freq = 580.0 + 180.0 * p + vibrato;
                    return 0.8 * Math.Sin(2.0 * Math.PI * freq * t) + 0.2 * Math.Sin(4.0 * Math.PI * freq * t);
                }, 0.34, 0.22);
                break;

            case "capibara":
                wav = BuildWav((t, p) => {
                    double freq = p < 0.48 ? 330.0 : 440.0;
                    double localP = p < 0.48 ? (p / 0.48) : ((p - 0.48) / 0.52);
                    double decay = Math.Exp(-3.5 * localP);
                    return Math.Sin(2.0 * Math.PI * freq * t) * decay;
                }, 0.28, 0.30);
                break;

            case "ajolote":
                wav = BuildWav((t, p) => {
                    double localP = p < 0.55 ? (p / 0.55) : ((p - 0.55) / 0.45);
                    double startF = p < 0.55 ? 380.0 : 520.0;
                    double endF   = p < 0.55 ? 920.0 : 1180.0;
                    double freq = startF + (endF - startF) * localP * localP;
                    return Math.Sin(2.0 * Math.PI * freq * t);
                }, 0.25, 0.24);
                break;

            case "scared":
                // Cartoon panicked "aaah!" warble when thrown!
                wav = BuildWav((t, p) => {
                    double vibrato = 55.0 * Math.Sin(2.0 * Math.PI * 24.0 * t);
                    double freq = 860.0 - 260.0 * p + vibrato;
                    double ph = 2.0 * Math.PI * freq * t;
                    return 0.72 * Math.Sin(ph) + 0.28 * Math.Sin(2.0 * ph);
                }, 0.36, 0.22);
                break;

            case "boing":
                wav = BuildWav((t, p) => {
                    double freq = 240.0 + 380.0 * Math.Sin(p * Math.PI * 0.85) + 45.0 * Math.Sin(2.0 * Math.PI * 18.0 * t);
                    return Math.Sin(2.0 * Math.PI * freq * t) * Math.Exp(-2.2 * p);
                }, 0.14, 0.20);
                break;

            case "celebrate":
                wav = BuildWav((t, p) => {
                    double freq = p < 0.22 ? 523.25 : (p < 0.44 ? 659.25 : (p < 0.66 ? 783.99 : 1046.5));
                    return 0.75 * Math.Sin(2.0 * Math.PI * freq * t) + 0.25 * Math.Sin(4.0 * Math.PI * freq * t);
                }, 0.45, 0.24);
                break;

            case "fire":
                // Fiery whoosh + low angry rumble when tokens are spent!
                Random frng = new Random(42);
                wav = BuildWav((t, p) => {
                    double rumble = Math.Sin(2.0 * Math.PI * (145.0 - 55.0 * p) * t);
                    double noise = (frng.NextDouble() * 2.0 - 1.0) * (1.0 - 0.5 * p);
                    return 0.55 * rumble + 0.45 * noise;
                }, 0.32, 0.24);
                break;

            case "token":
                wav = BuildWav((t, p) => {
                    double freq = p < 0.45 ? 1046.5 : 1318.5;
                    double decay = Math.Exp(-4.0 * p);
                    return Math.Sin(2.0 * Math.PI * freq * t) * decay;
                }, 0.18, 0.13);
                break;

            case "switch":
                wav = BuildWav((t, p) => {
                    double freq = p < 0.5 ? 523.25 : 783.99;
                    return Math.Sin(2.0 * Math.PI * freq * t);
                }, 0.16, 0.20);
                break;

            default:
                wav = BuildWav((t, p) => {
                    double freq = 480.0 + 220.0 * p;
                    return Math.Sin(2.0 * Math.PI * freq * t);
                }, 0.08, 0.18);
                break;
        }
        if (wav != null) PlayBytes(wav);
    }
}

public class ConfettiParticle
{
    public UIElement El;
    public double X, Y, VX, VY, Life, MaxLife;
}

public class UsageSnapshot
{
    public long GlobalTokens;
    public bool HasQuota;
    public double RemainingFraction;
    public bool HasReset;
    public DateTime ResetUtc;
}

public class PetNativeEngine
{
    public Window Win;
    public ScaleTransform FlipTransform;
    public ScaleTransform SquashTransform;
    public TranslateTransform BobTransform;
    public RotateTransform TiltTransform;
    public TranslateTransform LeftLimbTransform;
    public TranslateTransform RightLimbTransform;
    public RotateTransform LeftArmTransform;
    public RotateTransform RightArmTransform;
    public RotateTransform TailRotateTransform;
    public string CurrentPetId = "gato";
    public Canvas FxCanvas;
    public TextBlock ZzzText;
    public TranslateTransform ZzzTransform;
    public TextBlock DeltaText;
    public Border BubbleBorder;
    public UIElement ExtraAnimEl;
    public UIElement FireElement;
    public ScaleTransform FireScaleTransform;

    public bool SoundEnabled = true;
    public bool WalkEnabled = true;
    public bool PhysicsEnabled = true;
    public bool MenuOpen = false;
    public string QuotaState = "good";

    public Action<string> OnMoodChange;
    public Action OnSaveState;
    public Action OnPetClick;
    public Action OnDoubleClick;
    public Action OnThrowStart;

    private Stopwatch _sw = Stopwatch.StartNew();
    private double _lastTime = 0;
    private double _elapsed = 0;
    private Random _rng = new Random();

    // Drag & Throw (px/sec)
    private bool _isDragging = false;
    private bool _wasDragged = false;
    private double _dragOffX, _dragOffY;
    private double _dragStartX, _dragStartY;
    private double _prevX, _prevY, _prevSampleTime;
    private double _vx = 0, _vy = 0; // px/sec
    private bool _isFlying = false;
    private DateTime _lastClickUtc = DateTime.MinValue;

    // Jump, Walk & Sleep
    private double _jumpY = 0, _jumpVy = 0;
    private double _walkTimeLeft = 0;
    private double _walkPauseLeft = 4.0;
    private double _walkVx = 0;
    private bool _isSleeping = false;
    private DateTime _lastActivityUtc = DateTime.UtcNow;

    // Mood timers (seconds)
    private double _happyTimeLeft = 0;
    private double _angryTimeLeft = 0;
    private double _blinkCountdown = 3.0;
    private double _blinkTimeLeft = 0;
    private double _bubbleTimeLeft = 0;
    private double _deltaTimeLeft = 0;
    private string _currentMood = "normal";

    // Confetti
    private List<ConfettiParticle> _confetti = new List<ConfettiParticle>();

    // Async Usage Polling
    private string _brainDir;
    private string _lsAddress;
    private string _csrfToken;
    private Dictionary<string, Tuple<string, long>> _fileCache = new Dictionary<string, Tuple<string, long>>();
    private DateTime _lastQuotaHttpUtc = DateTime.MinValue;
    private double _cachedRem = -1;
    private DateTime _cachedResetUtc = DateTime.MinValue;
    private bool _pollInFlight = false;
    private static Regex _rxDate = new Regex("\"created_at\"\\s*:\\s*\"([^\"]+)\"", RegexOptions.Compiled);
    private static Regex _rxIn   = new Regex("\"input_tokens\"\\s*:\\s*(\\d+)", RegexOptions.Compiled);
    private static Regex _rxOut  = new Regex("\"output_tokens\"\\s*:\\s*(\\d+)", RegexOptions.Compiled);
    private static Regex _rxQuota = new Regex("\"label\"\\s*:\\s*\"(Gemini[^\"]+)\"[\\s\\S]*?\"remainingFraction\"\\s*:\\s*([0-9\\.eE\\-]+)[\\s\\S]*?\"resetTime\"\\s*:\\s*\"([^\"]+)\"", RegexOptions.Compiled);
    private static Regex _rxQuotaAny = new Regex("\"remainingFraction\"\\s*:\\s*([0-9\\.eE\\-]+)[\\s\\S]*?\"resetTime\"\\s*:\\s*\"([^\"]+)\"", RegexOptions.Compiled);

    public void ConfigurePoller(string brainDir, string lsAddress, string csrfToken)
    {
        _brainDir = brainDir;
        _lsAddress = lsAddress;
        _csrfToken = csrfToken;
    }

    public void Start()
    {
        _lastTime = _sw.Elapsed.TotalSeconds;
        CompositionTarget.Rendering += OnRenderFrame;
    }

    public void Stop()
    {
        CompositionTarget.Rendering -= OnRenderFrame;
    }

    public void WakeUp()
    {
        _lastActivityUtc = DateTime.UtcNow;
        if (_isSleeping)
        {
            _isSleeping = false;
            if (ZzzText != null) ZzzText.Opacity = 0;
            SetMood("normal");
        }
    }

    public void TriggerHappy(double seconds, double jumpVelocity)
    {
        WakeUp();
        _angryTimeLeft = 0;
        if (FireElement != null) FireElement.Visibility = Visibility.Collapsed;
        _happyTimeLeft = Math.Max(_happyTimeLeft, seconds);
        if (jumpVelocity != 0) _jumpVy = jumpVelocity;
        SetMood("happy");
    }

    public void TriggerAngry(double seconds)
    {
        WakeUp();
        _happyTimeLeft = 0;
        _angryTimeLeft = Math.Max(_angryTimeLeft, seconds);
        if (FireElement != null) FireElement.Visibility = Visibility.Visible;
        SetMood("angry");
    }

    public void ShowBubble(double seconds)
    {
        _bubbleTimeLeft = seconds;
        if (BubbleBorder != null) BubbleBorder.Visibility = Visibility.Visible;
    }

    public void ShowDelta(string text)
    {
        if (DeltaText != null)
        {
            DeltaText.Text = text;
            DeltaText.Opacity = 1.0;
        }
        _deltaTimeLeft = 2.0;
    }

    public void AddConfettiParticle(UIElement el, double x, double y, double vx, double vy, double life)
    {
        _confetti.Add(new ConfettiParticle { El = el, X = x, Y = y, VX = vx, VY = vy, Life = life, MaxLife = life });
    }

    public void BeginDrag(UIElement captureTarget)
    {
        WakeUp();
        _isFlying = false;
        _walkTimeLeft = 0;
        _isDragging = true;
        _wasDragged = false;

        var cur = System.Windows.Forms.Cursor.Position;
        double dpiX = 1.0, dpiY = 1.0;
        var src = PresentationSource.FromVisual(Win);
        if (src != null && src.CompositionTarget != null)
        {
            dpiX = src.CompositionTarget.TransformFromDevice.M11;
            dpiY = src.CompositionTarget.TransformFromDevice.M22;
        }
        double sx = cur.X * dpiX;
        double sy = cur.Y * dpiY;

        _dragStartX = sx;
        _dragStartY = sy;
        _prevX = sx;
        _prevY = sy;
        _prevSampleTime = _sw.Elapsed.TotalSeconds;
        _dragOffX = sx - Win.Left;
        _dragOffY = sy - Win.Top;
        _vx = 0;
        _vy = 0;
        captureTarget.CaptureMouse();
    }

    public void MoveDrag()
    {
        if (!_isDragging) return;
        var cur = System.Windows.Forms.Cursor.Position;
        double dpiX = 1.0, dpiY = 1.0;
        var src = PresentationSource.FromVisual(Win);
        if (src != null && src.CompositionTarget != null)
        {
            dpiX = src.CompositionTarget.TransformFromDevice.M11;
            dpiY = src.CompositionTarget.TransformFromDevice.M22;
        }
        double sx = cur.X * dpiX;
        double sy = cur.Y * dpiY;

        if (Math.Abs(sx - _dragStartX) > 5 || Math.Abs(sy - _dragStartY) > 5)
            _wasDragged = true;

        double now = _sw.Elapsed.TotalSeconds;
        double dt = now - _prevSampleTime;
        if (dt > 0.004)
        {
            double instVx = (sx - _prevX) / dt;
            double instVy = (sy - _prevY) / dt;
            _vx = _vx * 0.35 + instVx * 0.65;
            _vy = _vy * 0.35 + instVy * 0.65;
            _prevX = sx;
            _prevY = sy;
            _prevSampleTime = now;
        }

        Win.Left = sx - _dragOffX;
        Win.Top  = sy - _dragOffY;

        if (FlipTransform != null)
        {
            if (_vx < -120) FlipTransform.ScaleX = -1;
            else if (_vx > 120) FlipTransform.ScaleX = 1;
        }
        if (TiltTransform != null)
        {
            double tilt = Math.Max(-18, Math.Min(18, _vx * 0.012));
            TiltTransform.Angle = tilt;
        }
    }

    public void EndDrag(UIElement captureTarget)
    {
        if (!_isDragging) return;
        _isDragging = false;
        captureTarget.ReleaseMouseCapture();

        // Decay velocity if user paused right before releasing
        double pauseDt = _sw.Elapsed.TotalSeconds - _prevSampleTime;
        if (pauseDt > 0.09)
        {
            _vx = 0;
            _vy = 0;
        }

        if (!_wasDragged)
        {
            if (TiltTransform != null) TiltTransform.Angle = 0;
            var nowUtc = DateTime.UtcNow;
            if ((nowUtc - _lastClickUtc).TotalMilliseconds < 360)
            {
                _lastClickUtc = DateTime.MinValue;
                if (OnDoubleClick != null) OnDoubleClick();
            }
            else
            {
                _lastClickUtc = nowUtc;
                if (OnPetClick != null) OnPetClick();
            }
        }
        else
        {
            double speed = Math.Sqrt(_vx * _vx + _vy * _vy);
            if (PhysicsEnabled && speed > 280.0)
            {
                double maxSpeed = 2400.0;
                if (speed > maxSpeed)
                {
                    _vx *= maxSpeed / speed;
                    _vy *= maxSpeed / speed;
                }
                _isFlying = true;
                _angryTimeLeft = 0;
                _happyTimeLeft = 0;
                if (FireElement != null) FireElement.Visibility = Visibility.Collapsed;
                SetMood("scared");
                if (SoundEnabled) PetSoundEngine.Play("scared");
                if (OnThrowStart != null) OnThrowStart();
            }
            else
            {
                if (TiltTransform != null) TiltTransform.Angle = 0;
                if (OnSaveState != null) OnSaveState();
            }
        }
        _wasDragged = false;
    }

    private void SetMood(string mood)
    {
        if (_currentMood == mood) return;
        _currentMood = mood;
        if (OnMoodChange != null) OnMoodChange(mood);
    }

    private void OnRenderFrame(object sender, EventArgs e)
    {
        double now = _sw.Elapsed.TotalSeconds;
        double dt = now - _lastTime;
        _lastTime = now;
        if (dt <= 0) return;
        if (dt > 0.05) dt = 0.05;
        _elapsed += dt;

        var wa = SystemParameters.WorkArea;
        double winW = Win.ActualWidth > 0 ? Win.ActualWidth : 196;
        double winH = Win.ActualHeight > 0 ? Win.ActualHeight : 230;

        // 1. Snappy 60-144 FPS Throw & Bounce Physics
        if (_isFlying && !_isDragging && !MenuOpen)
        {
            _vy += 2200.0 * dt; // crisp natural gravity (px/s^2)
            double nextL = Win.Left + _vx * dt;
            double nextT = Win.Top  + _vy * dt;
            bool bounced = false;

            if (nextL < wa.Left)
            {
                nextL = wa.Left;
                _vx = Math.Abs(_vx) * 0.72;
                bounced = true;
            }
            else if (nextL + winW > wa.Right)
            {
                nextL = wa.Right - winW;
                _vx = -Math.Abs(_vx) * 0.72;
                bounced = true;
            }

            if (nextT < wa.Top)
            {
                nextT = wa.Top;
                _vy = Math.Abs(_vy) * 0.68;
                bounced = true;
            }
            else if (nextT + winH > wa.Bottom)
            {
                nextT = wa.Bottom - winH;
                if (_vy > 180) bounced = true;
                _vy = -Math.Abs(_vy) * 0.58;
                _vx *= Math.Pow(0.25, dt); // floor friction
            }

            Win.Left = nextL;
            Win.Top  = nextT;

            if (FlipTransform != null)
            {
                if (_vx < -40) FlipTransform.ScaleX = -1;
                else if (_vx > 40) FlipTransform.ScaleX = 1;
            }
            if (TiltTransform != null)
            {
                TiltTransform.Angle = Math.Max(-22, Math.Min(22, _vx * 0.014));
            }

            if (bounced && SoundEnabled) PetSoundEngine.Play("boing");

            // Frantic flailing paws & arms while flying scared!
            double flail = _elapsed * 38.0;
            if (LeftLimbTransform != null) { LeftLimbTransform.X = Math.Sin(flail) * 5.0; LeftLimbTransform.Y = Math.Cos(flail) * 5.5; }
            if (RightLimbTransform != null) { RightLimbTransform.X = Math.Sin(flail + Math.PI) * 5.0; RightLimbTransform.Y = Math.Cos(flail + Math.PI) * 5.5; }
            if (LeftArmTransform != null) LeftArmTransform.Angle = Math.Sin(flail) * 35.0;
            if (RightArmTransform != null) RightArmTransform.Angle = -Math.Sin(flail) * 35.0;

            if ((nextT + winH >= wa.Bottom - 2.0) && Math.Abs(_vy) < 95.0 && Math.Abs(_vx) < 35.0)
            {
                _isFlying = false;
                _vx = 0;
                _vy = 0;
                if (TiltTransform != null) TiltTransform.Angle = 0;
                SetMood(QuotaState == "panic" ? "panic" : "normal");
                if (OnSaveState != null) OnSaveState();
            }
        }
        // 2. Silky Autonomous Walking & Sleep Mode
        else if (!_isDragging && WalkEnabled && !MenuOpen)
        {
            double idleSec = (DateTime.UtcNow - _lastActivityUtc).TotalSeconds;
            if (idleSec > 180.0)
            {
                if (!_isSleeping)
                {
                    _isSleeping = true;
                    _walkTimeLeft = 0;
                    SetMood("blink");
                }
                double zPhase = (_elapsed * 0.65) % 1.0;
                if (ZzzText != null) ZzzText.Opacity = Math.Sin(zPhase * Math.PI);
                if (ZzzTransform != null)
                {
                    ZzzTransform.Y = -zPhase * 18.0;
                    ZzzTransform.X = Math.Sin(zPhase * 6.283) * 3.5;
                }
            }
            else
            {
                if (_walkTimeLeft > 0)
                {
                    _walkTimeLeft -= dt;
                    double nextL = Win.Left + _walkVx * dt;
                    if (nextL < wa.Left + 8 || nextL + winW > wa.Right - 8)
                    {
                        _walkVx = -_walkVx;
                    }
                    else
                    {
                        Win.Left = nextL;
                    }
                    if (FlipTransform != null) FlipTransform.ScaleX = _walkVx < 0 ? -1 : 1;
                    if (CurrentPetId == "fantasma")
                    {
                        if (TiltTransform != null) TiltTransform.Angle = (_walkVx > 0 ? 11.0 : -11.0) + Math.Sin(_elapsed * 7.0) * 3.0;
                    }
                    else if (CurrentPetId == "gaturro")
                    {
                        if (TiltTransform != null) TiltTransform.Angle = Math.Sin(_elapsed * 13.0) * 8.5;
                    }
                    else
                    {
                        double stepRate = CurrentPetId == "capibara" ? 13.0 : (CurrentPetId == "robot" ? 15.0 : 17.0);
                        if (TiltTransform != null) TiltTransform.Angle = Math.Sin(_elapsed * stepRate) * 4.0;
                    }

                    if (_walkTimeLeft <= 0)
                    {
                        _walkPauseLeft = 4.5 + _rng.NextDouble() * 7.5;
                        if (TiltTransform != null) TiltTransform.Angle = 0;
                        if (OnSaveState != null) OnSaveState();
                    }
                }
                else
                {
                    if (TiltTransform != null && Math.Abs(TiltTransform.Angle) > 0.1)
                        TiltTransform.Angle *= Math.Pow(0.02, dt);

                    _walkPauseLeft -= dt;
                    if (_walkPauseLeft <= 0)
                    {
                        double dir = _rng.Next(2) == 0 ? -1.0 : 1.0;
                        _walkVx = dir * (90.0 + _rng.NextDouble() * 65.0); // smooth 90-155 px/s
                        _walkTimeLeft = 1.6 + _rng.NextDouble() * 2.8;
                    }
                }
            }
        }
        else if (!_isDragging && TiltTransform != null && Math.Abs(TiltTransform.Angle) > 0.1)
        {
            TiltTransform.Angle *= Math.Pow(0.02, dt);
        }

        // 3. Smooth Jump, Stepping Gait & Limb Animations
        if (_jumpY < 0 || _jumpVy != 0)
        {
            _jumpY += _jumpVy * dt;
            _jumpVy += 1100.0 * dt;
            if (_jumpY >= 0)
            {
                _jumpY = 0;
                _jumpVy = 0;
            }
        }

        if (_walkTimeLeft > 0 && !_isDragging && !_isFlying)
        {
            if (CurrentPetId == "fantasma")
            {
                if (BobTransform != null) BobTransform.Y = Math.Sin(_elapsed * 6.5) * 6.0 + _jumpY;
                if (LeftLimbTransform != null) { LeftLimbTransform.X = 0; LeftLimbTransform.Y = Math.Sin(_elapsed * 10.0) * 4.0; }
                if (RightLimbTransform != null) { RightLimbTransform.X = 0; RightLimbTransform.Y = Math.Sin(_elapsed * 10.0 + 1.8) * 4.0; }
                if (TailRotateTransform != null) TailRotateTransform.Angle = Math.Sin(_elapsed * 8.0) * 14.0;
            }
            else
            {
                double stepRate = CurrentPetId == "capibara" ? 13.0 : (CurrentPetId == "robot" ? 15.0 : 17.0);
                double s = _elapsed * stepRate;
                double strideX = CurrentPetId == "capibara" ? 4.2 : 5.6;
                double liftY   = CurrentPetId == "robot" ? 5.2 : 4.5;

                // Crisp footstep hop (two hops per full stride cycle)
                double hopAbs = Math.Abs(Math.Sin(s));
                double stepHop = -hopAbs * (CurrentPetId == "gaturro" ? 6.5 : (CurrentPetId == "capibara" ? 3.5 : 4.8));
                if (BobTransform != null) BobTransform.Y = stepHop + _jumpY;

                // Elastic cartoon squash & stretch on each step!
                if (SquashTransform != null)
                {
                    double sq = (hopAbs - 0.5) * (CurrentPetId == "gaturro" ? 0.14 : 0.06);
                    SquashTransform.ScaleX = 1.0 - sq;
                    SquashTransform.ScaleY = 1.0 + sq;
                }

                // Alternating left & right paws: lift when swinging forward, plant on ground when pushing back
                if (LeftLimbTransform != null)
                {
                    LeftLimbTransform.X = Math.Sin(s) * strideX;
                    LeftLimbTransform.Y = Math.Min(0.0, Math.Cos(s) * liftY);
                }
                if (RightLimbTransform != null)
                {
                    RightLimbTransform.X = Math.Sin(s + Math.PI) * strideX;
                    RightLimbTransform.Y = Math.Min(0.0, Math.Cos(s + Math.PI) * liftY);
                }
                if (TailRotateTransform != null)
                {
                    TailRotateTransform.Angle = Math.Sin(s * 1.1) * 14.0;
                }
                if (LeftArmTransform != null) LeftArmTransform.Angle = -Math.Sin(s) * 24.0;
                if (RightArmTransform != null) RightArmTransform.Angle = Math.Sin(s) * 24.0;
            }
        }
        else
        {
            double bobAmp = _isSleeping ? 1.8 : 3.2;
            double bobFreq = _isSleeping ? 1.5 : 2.6;
            if (BobTransform != null)
                BobTransform.Y = Math.Sin(_elapsed * bobFreq) * bobAmp + _jumpY;

            double relax = Math.Pow(0.005, dt);
            if (LeftLimbTransform != null) { LeftLimbTransform.X *= relax; LeftLimbTransform.Y *= relax; }
            if (RightLimbTransform != null) { RightLimbTransform.X *= relax; RightLimbTransform.Y *= relax; }
            if (LeftArmTransform != null) LeftArmTransform.Angle *= relax;
            if (RightArmTransform != null) RightArmTransform.Angle *= relax;
            if (SquashTransform != null)
            {
                SquashTransform.ScaleX = 1.0 + (SquashTransform.ScaleX - 1.0) * relax;
                SquashTransform.ScaleY = 1.0 + (SquashTransform.ScaleY - 1.0) * relax;
            }
            if (TailRotateTransform != null)
            {
                TailRotateTransform.Angle = _isSleeping ? 0 : Math.Sin(_elapsed * 2.8) * 6.0;
            }
        }

        if (ExtraAnimEl != null)
            ExtraAnimEl.Opacity = 0.72 + 0.28 * Math.Sin(_elapsed * 4.5);

        // 4. Confetti Update
        for (int i = _confetti.Count - 1; i >= 0; i--)
        {
            var p = _confetti[i];
            p.X += p.VX * dt;
            p.Y += p.VY * dt;
            p.VY += 420.0 * dt;
            p.Life -= dt;
            Canvas.SetLeft(p.El, p.X);
            Canvas.SetTop(p.El, p.Y);
            p.El.Opacity = Math.Max(0.0, p.Life / p.MaxLife);
            if (p.Life <= 0)
            {
                if (FxCanvas != null) FxCanvas.Children.Remove(p.El);
                _confetti.RemoveAt(i);
            }
        }

        // 5. Mood, Fire Aura & Blink
        if (_isFlying)
        {
            SetMood("scared");
        }
        else if (_angryTimeLeft > 0)
        {
            _angryTimeLeft -= dt;
            SetMood("angry");
            if (FireElement != null) FireElement.Visibility = Visibility.Visible;
            if (FireScaleTransform != null)
            {
                FireScaleTransform.ScaleY = 0.90 + 0.22 * Math.Sin(_elapsed * 28.0) + 0.10 * Math.Cos(_elapsed * 43.0);
                FireScaleTransform.ScaleX = 0.94 + 0.10 * Math.Cos(_elapsed * 31.0);
            }
            if (BobTransform != null) BobTransform.X = Math.Sin(_elapsed * 55.0) * 2.2;

            if (_angryTimeLeft <= 0)
            {
                if (FireElement != null) FireElement.Visibility = Visibility.Collapsed;
                if (BobTransform != null) BobTransform.X = 0;
                SetMood(QuotaState == "panic" ? "panic" : "normal");
            }
        }
        else if (_isSleeping)
        {
            if (BobTransform != null) BobTransform.X = 0;
            SetMood("blink");
        }
        else if (_happyTimeLeft > 0)
        {
            if (BobTransform != null) BobTransform.X = 0;
            _happyTimeLeft -= dt;
            if (_happyTimeLeft <= 0)
                SetMood(QuotaState == "panic" ? "panic" : "normal");
        }
        else if (QuotaState == "panic")
        {
            if (BobTransform != null) BobTransform.X = 0;
            SetMood("panic");
        }
        else
        {
            if (BobTransform != null) BobTransform.X = 0;
            if (_blinkTimeLeft > 0)
            {
                _blinkTimeLeft -= dt;
                if (_blinkTimeLeft <= 0) SetMood("normal");
            }
            else
            {
                _blinkCountdown -= dt;
                if (_blinkCountdown <= 0)
                {
                    SetMood("blink");
                    _blinkTimeLeft = 0.13;
                    _blinkCountdown = 2.6 + _rng.NextDouble() * 3.2;
                }
            }
        }

        if (_bubbleTimeLeft > 0)
        {
            _bubbleTimeLeft -= dt;
            if (_bubbleTimeLeft <= 0 && BubbleBorder != null)
                BubbleBorder.Visibility = Visibility.Collapsed;
        }

        if (_deltaTimeLeft > 0)
        {
            _deltaTimeLeft -= dt;
            if (DeltaText != null)
                DeltaText.Opacity = Math.Max(0.0, Math.Min(1.0, _deltaTimeLeft));
        }
    }

    // Background thread usage poller (zero UI thread blocking!)
    public void PollUsageAsync(Action<UsageSnapshot> onDone)
    {
        if (_pollInFlight) return;
        _pollInFlight = true;
        Task.Run(() =>
        {
            try
            {
                var snap = CollectUsage();
                Win.Dispatcher.BeginInvoke(new Action(() =>
                {
                    try { onDone(snap); } catch { }
                    _pollInFlight = false;
                }));
            }
            catch
            {
                _pollInFlight = false;
            }
        });
    }

    private UsageSnapshot CollectUsage()
    {
        var snap = new UsageSnapshot();
        var nowUtc = DateTime.UtcNow;

        // Refresh LS quota every 6s on background thread
        if (!string.IsNullOrEmpty(_lsAddress) && (nowUtc - _lastQuotaHttpUtc).TotalSeconds >= 6.0)
        {
            _lastQuotaHttpUtc = nowUtc;
            try
            {
                var req = (HttpWebRequest)WebRequest.Create("http://" + _lsAddress + "/exa.language_server_pb.LanguageServerService/GetUserStatus");
                req.Method = "POST";
                req.ContentType = "application/json";
                req.Timeout = 2500;
                if (!string.IsNullOrEmpty(_csrfToken)) req.Headers["x-codeium-csrf-token"] = _csrfToken;
                byte[] body = Encoding.UTF8.GetBytes("{}");
                req.ContentLength = body.Length;
                using (var rs = req.GetRequestStream()) rs.Write(body, 0, body.Length);
                using (var resp = (HttpWebResponse)req.GetResponse())
                using (var sr = new StreamReader(resp.GetResponseStream()))
                {
                    string json = sr.ReadToEnd();
                    var m = _rxQuota.Match(json);
                    if (m.Success)
                    {
                        double val;
                        if (double.TryParse(m.Groups[2].Value, System.Globalization.NumberStyles.Any, System.Globalization.CultureInfo.InvariantCulture, out val))
                            _cachedRem = val;
                        DateTime rt;
                        if (DateTime.TryParse(m.Groups[3].Value, out rt))
                            _cachedResetUtc = rt.ToUniversalTime();
                    }
                    else
                    {
                        var m2 = _rxQuotaAny.Match(json);
                        if (m2.Success)
                        {
                            double val;
                            if (double.TryParse(m2.Groups[1].Value, System.Globalization.NumberStyles.Any, System.Globalization.CultureInfo.InvariantCulture, out val))
                                _cachedRem = val;
                            DateTime rt;
                            if (DateTime.TryParse(m2.Groups[2].Value, out rt))
                                _cachedResetUtc = rt.ToUniversalTime();
                        }
                    }
                }
            }
            catch { }
        }

        if (_cachedRem >= 0)
        {
            snap.HasQuota = true;
            snap.RemainingFraction = _cachedRem;
        }
        if (_cachedResetUtc > DateTime.MinValue)
        {
            snap.HasReset = true;
            snap.ResetUtc = _cachedResetUtc;
        }

        DateTime windowStart = snap.HasReset ? snap.ResetUtc.AddHours(-5) : nowUtc.AddHours(-5);
        long total = 0;

        if (!string.IsNullOrEmpty(_brainDir) && Directory.Exists(_brainDir))
        {
            foreach (var dir in Directory.GetDirectories(_brainDir))
            {
                string tp = System.IO.Path.Combine(dir, ".system_generated\\logs\\transcript.jsonl");
                if (!File.Exists(tp)) continue;
                var fi = new FileInfo(tp);
                if (fi.LastWriteTimeUtc < windowStart) continue;

                string sig = fi.Length + "|" + fi.LastWriteTimeUtc.Ticks + "|" + windowStart.Ticks;
                Tuple<string, long> cached;
                if (_fileCache.TryGetValue(tp, out cached) && cached.Item1 == sig)
                {
                    total += cached.Item2;
                }
                else
                {
                    long sum = ParseTranscript(tp, windowStart);
                    _fileCache[tp] = Tuple.Create(sig, sum);
                    total += sum;
                }
            }
        }
        snap.GlobalTokens = total;
        return snap;
    }

    private long ParseTranscript(string path, DateTime windowStartUtc)
    {
        long sum = 0;
        try
        {
            using (var fs = File.Open(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            using (var sr = new StreamReader(fs))
            {
                string line;
                while ((line = sr.ReadLine()) != null)
                {
                    if (line.IndexOf("\"input_tokens\"", StringComparison.Ordinal) < 0) continue;
                    bool ok = true;
                    var md = _rxDate.Match(line);
                    if (md.Success)
                    {
                        DateTime dt;
                        if (DateTime.TryParse(md.Groups[1].Value, out dt) && dt.ToUniversalTime() < windowStartUtc)
                            ok = false;
                    }
                    if (!ok) continue;
                    var mi = _rxIn.Match(line);
                    var mo = _rxOut.Match(line);
                    if (mi.Success) sum += long.Parse(mi.Groups[1].Value);
                    if (mo.Success) sum += long.Parse(mo.Groups[1].Value);
                }
            }
        }
        catch { }
        return sum;
    }
}
"@

function U([string]$s) {
    return [System.Text.RegularExpressions.Regex]::Unescape($s)
}

# --- Pets & Accessories Metadata ---
$script:PetOrder = @("gato", "robot", "fantasma", "capibara", "ajolote")
$script:AccOrder = @("ninguno", "lentes", "corona", "audifonos", "gorrito")
$script:AccNames = @{
    "ninguno"   = "Sin accesorio"
    "lentes"    = "Lentes de sol"
    "corona"    = "Corona dorada"
    "audifonos" = (U "Aud\u00EDfonos")
    "gorrito"   = "Gorrito de fiesta"
}

$script:PetMeta = @{
    "gato" = @{
        Name    = "Michi (Gato)"
        Phrases = @(
            (U "\u00A1Miau! Cuota bajo control"),
            (U "Ronroneando a 60 FPS..."),
            (U "\u00A1Dame m\u00E1s caricias!"),
            (U "\u00A1L\u00E1nzame por la pantalla!")
        )
    }
    "robot" = @{
        Name    = "Neo-Bot (Robot)"
        Phrases = @(
            (U "Beep boop! Turbo activado"),
            (U "Calculando tu cuota de 5h..."),
            (U "Propulsores de rebote listos"),
            (U "Tokens globales sincronizados")
        )
    }
    "fantasma" = @{
        Name    = "Boo (Fantasmita)"
        Phrases = @(
            (U "\u00A1Booo! Aqu\u00ED cuidando tus tokens"),
            (U "Flotando s\u00FAper suave..."),
            (U "Esp\u00EDritu de la productividad"),
            (U "\u00A1Magia pura en tu pantalla!")
        )
    }
    "capibara" = @{
        Name    = "Capi (Capibara)"
        Phrases = @(
            (U "Tranquilo... queda cuota de sobra"),
            (U "Mi naranjita y yo te apoyamos"),
            (U "Cero estr\u00E9s, puro flow"),
            (U "Modo chill paseando")
        )
    }
    "ajolote" = @{
        Name    = "Axo (Ajolote)"
        Phrases = @(
            (U "\u00A1Glup glup! Qu\u00E9 buen ritmo"),
            (U "Regenerando ideas geniales..."),
            (U "\u00A1Burbujitas de creatividad!"),
            (U "Sonrisa de ajolote para ti")
        )
    }
}

$script:State = @{
    pet       = "gato"
    accessory = "ninguno"
    scale     = 1.0
    sound     = $true
    showUsage = $true
    hideHud   = $false
    topmost   = $true
    walk      = $true
    physics   = $true
    left      = -1.0
    top       = -1.0
    menuLeft  = -1.0
    menuTop   = -1.0
}

if (Test-Path $StateFile) {
    try {
        $saved = Get-Content $StateFile -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($saved.pet -and $script:PetOrder -contains $saved.pet) { $script:State.pet = [string]$saved.pet }
        if ($saved.accessory -and $script:AccOrder -contains $saved.accessory) { $script:State.accessory = [string]$saved.accessory }
        if ($null -ne $saved.scale -and $saved.scale -ge 0.55 -and $saved.scale -le 2.2) { $script:State.scale = [double]$saved.scale }
        if ($null -ne $saved.sound) { $script:State.sound = [bool]$saved.sound }
        if ($null -ne $saved.showUsage) { $script:State.showUsage = [bool]$saved.showUsage }
        if ($null -ne $saved.hideHud) { $script:State.hideHud = [bool]$saved.hideHud }
        if ($null -ne $saved.topmost) { $script:State.topmost = [bool]$saved.topmost }
        if ($null -ne $saved.walk) { $script:State.walk = [bool]$saved.walk }
        if ($null -ne $saved.physics) { $script:State.physics = [bool]$saved.physics }
        if ($null -ne $saved.left) { $script:State.left = [double]$saved.left }
        if ($null -ne $saved.top) { $script:State.top = [double]$saved.top }
        if ($null -ne $saved.menuLeft) { $script:State.menuLeft = [double]$saved.menuLeft }
        if ($null -ne $saved.menuTop) { $script:State.menuTop = [double]$saved.menuTop }
    } catch { }
}

if ($Pet -and $script:PetOrder -contains $Pet.ToLower()) { $script:State.pet = $Pet.ToLower() }
if ($Accessory -and $script:AccOrder -contains $Accessory.ToLower()) { $script:State.accessory = $Accessory.ToLower() }
if ($Scale -ge 0.55 -and $Scale -le 2.2) { $script:State.scale = $Scale }
if ($Sound -ne "") { $script:State.sound = ($Sound -eq "true" -or $Sound -eq "1" -or $Sound -eq "on") }
if ($ShowUsage -ne "") { $script:State.showUsage = ($ShowUsage -eq "true" -or $ShowUsage -eq "1" -or $ShowUsage -eq "on") }
if ($Walk -ne "") { $script:State.walk = ($Walk -eq "true" -or $Walk -eq "1" -or $Walk -eq "on") }
if ($Physics -ne "") { $script:State.physics = ($Physics -eq "true" -or $Physics -eq "1" -or $Physics -eq "on") }
if ($HideHud -ne "") { $script:State.hideHud = ($HideHud -eq "true" -or $HideHud -eq "1" -or $HideHud -eq "on") }

function Save-State {
    try {
        if ($script:Window) {
            $script:State.left = [Math]::Round($script:Window.Left, 1)
            $script:State.top  = [Math]::Round($script:Window.Top, 1)
        }
        ($script:State | ConvertTo-Json -Compress) | Set-Content -Path $StateFile -Encoding UTF8
    } catch { }
}

function Play-Sfx([string]$kind) {
    if ($script:State.sound) { [PetSoundEngine]::Play($kind) }
}

# --- Minimalist Glassmorphic XAML ---
[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Token Pet"
        WindowStyle="None"
        AllowsTransparency="True"
        Background="Transparent"
        Topmost="True"
        ShowInTaskbar="False"
        SizeToContent="WidthAndHeight"
        ResizeMode="NoResize">
    <Grid x:Name="RootGrid" Background="Transparent" Margin="8">
        <StackPanel Orientation="Vertical" HorizontalAlignment="Center">
            <Border x:Name="BubbleBorder"
                    Background="#E6111827"
                    BorderBrush="#33FFFFFF"
                    BorderThickness="1"
                    CornerRadius="12"
                    Padding="10,4"
                    Margin="0,0,0,4"
                    HorizontalAlignment="Center"
                    Visibility="Collapsed"
                    MaxWidth="200">
                <Border.Effect>
                    <DropShadowEffect Color="#000000" BlurRadius="10" ShadowDepth="2" Opacity="0.4"/>
                </Border.Effect>
                <TextBlock x:Name="BubbleText"
                           Foreground="#F8FAFC"
                           FontFamily="Segoe UI"
                           FontSize="11"
                           FontWeight="SemiBold"
                           TextWrapping="Wrap"
                           TextAlignment="Center"/>
            </Border>

            <Grid x:Name="PetStage" HorizontalAlignment="Center" Cursor="Hand" Background="Transparent">
                <Grid.LayoutTransform>
                    <ScaleTransform x:Name="PetScaleTransform" ScaleX="1" ScaleY="1"/>
                </Grid.LayoutTransform>

                <TextBlock x:Name="DeltaFloatText"
                           Text=""
                           Foreground="#F87171"
                           FontFamily="Segoe UI"
                           FontSize="12.5"
                           FontWeight="Bold"
                           HorizontalAlignment="Right"
                           VerticalAlignment="Top"
                           Margin="0,2,2,0"
                           Opacity="0"
                           IsHitTestVisible="False">
                    <TextBlock.Effect>
                        <DropShadowEffect Color="#000000" BlurRadius="6" ShadowDepth="1" Opacity="0.8"/>
                    </TextBlock.Effect>
                </TextBlock>

                <TextBlock x:Name="ZzzText"
                           Text="Zzz"
                           Foreground="#93C5FD"
                           FontFamily="Segoe UI"
                           FontSize="13"
                           FontWeight="Bold"
                           HorizontalAlignment="Right"
                           VerticalAlignment="Top"
                           Margin="0,8,10,0"
                           Opacity="0"
                           IsHitTestVisible="False">
                    <TextBlock.RenderTransform>
                        <TranslateTransform x:Name="ZzzTransform" X="0" Y="0"/>
                    </TextBlock.RenderTransform>
                    <TextBlock.Effect>
                        <DropShadowEffect Color="#000000" BlurRadius="6" ShadowDepth="1" Opacity="0.7"/>
                    </TextBlock.Effect>
                </TextBlock>

                <Canvas x:Name="PetCanvas" Width="140" Height="140" Background="Transparent" RenderTransformOrigin="0.5,0.88">
                    <Canvas.RenderTransform>
                        <TransformGroup>
                            <ScaleTransform x:Name="PetFlipTransform" ScaleX="1" ScaleY="1"/>
                            <ScaleTransform x:Name="PetSquashTransform" ScaleX="1" ScaleY="1"/>
                            <RotateTransform x:Name="PetTiltTransform" Angle="0"/>
                            <TranslateTransform x:Name="PetBobTransform" X="0" Y="0"/>
                        </TransformGroup>
                    </Canvas.RenderTransform>
                </Canvas>

                <Canvas x:Name="FxCanvas" Width="140" Height="140" Background="Transparent" IsHitTestVisible="False"/>
            </Grid>

            <Border x:Name="QuotaWidget"
                    Background="#E60D1320"
                    BorderBrush="#2EFFFFFF"
                    BorderThickness="1"
                    CornerRadius="14"
                    Padding="11,7"
                    Margin="0,2,0,0"
                    HorizontalAlignment="Center"
                    MinWidth="176"
                    Cursor="Hand">
                <Border.Effect>
                    <DropShadowEffect Color="#000000" BlurRadius="14" ShadowDepth="3" Opacity="0.45"/>
                </Border.Effect>
                <StackPanel>
                    <Grid>
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="Auto"/>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                        </Grid.ColumnDefinitions>
                        <Ellipse x:Name="QuotaDot" Width="7" Height="7" Fill="#34D399" Margin="0,0,6,0" VerticalAlignment="Center"/>
                        <TextBlock x:Name="PctLabel"
                                   Grid.Column="1"
                                   Text="--%"
                                   Foreground="#FFFFFF"
                                   FontFamily="Segoe UI"
                                   FontSize="14.5"
                                   FontWeight="Bold"
                                   VerticalAlignment="Center"/>
                        <TextBlock x:Name="ResetLabel"
                                   Grid.Column="2"
                                   Text="5h"
                                   Foreground="#94A3B8"
                                   FontFamily="Segoe UI"
                                   FontSize="10.5"
                                   FontWeight="SemiBold"
                                   VerticalAlignment="Center"
                                   Margin="10,0,0,0"/>
                    </Grid>

                    <Grid Height="5" Margin="0,6,0,0">
                        <Border Background="#1E293B" CornerRadius="2.5"/>
                        <Grid>
                            <Grid.ColumnDefinitions>
                                <ColumnDefinition x:Name="BarFillCol" Width="1*"/>
                                <ColumnDefinition x:Name="BarEmptyCol" Width="0*"/>
                            </Grid.ColumnDefinitions>
                            <Border x:Name="BarFill" Grid.Column="0" Background="#34D399" CornerRadius="2.5"/>
                        </Grid>
                    </Grid>

                    <Grid x:Name="DetailRow" Margin="0,7,0,0" Visibility="Visible">
                        <Grid.ColumnDefinitions>
                            <ColumnDefinition Width="*"/>
                            <ColumnDefinition Width="Auto"/>
                            <ColumnDefinition Width="*"/>
                        </Grid.ColumnDefinitions>
                        <StackPanel Grid.Column="0">
                            <TextBlock Text="USADOS" Foreground="#64748B" FontFamily="Segoe UI" FontSize="8.5" FontWeight="Bold"/>
                            <TextBlock x:Name="UsedTokensLabel" Text="0" Foreground="#F1F5F9" FontFamily="Segoe UI" FontSize="12" FontWeight="Bold"/>
                        </StackPanel>
                        <Rectangle Grid.Column="1" Width="1" Fill="#22FFFFFF" Margin="8,2"/>
                        <StackPanel Grid.Column="2" HorizontalAlignment="Right">
                            <TextBlock Text="FALTAN" Foreground="#64748B" FontFamily="Segoe UI" FontSize="8.5" FontWeight="Bold" HorizontalAlignment="Right"/>
                            <TextBlock x:Name="RemTokensLabel" Text="--" Foreground="#7DD3FC" FontFamily="Segoe UI" FontSize="12" FontWeight="Bold" HorizontalAlignment="Right"/>
                        </StackPanel>
                    </Grid>
                </StackPanel>
            </Border>
        </StackPanel>
    </Grid>
</Window>
"@

$reader = New-Object System.Xml.XmlNodeReader $xaml
$script:Window = [Windows.Markup.XamlReader]::Load($reader)

$BubbleBorder      = $script:Window.FindName("BubbleBorder")
$BubbleText        = $script:Window.FindName("BubbleText")
$PetStage          = $script:Window.FindName("PetStage")
$PetScaleTransform = $script:Window.FindName("PetScaleTransform")
$PetCanvas         = $script:Window.FindName("PetCanvas")
$PetFlipTransform  = $script:Window.FindName("PetFlipTransform")
$PetSquashTransform = $script:Window.FindName("PetSquashTransform")
$PetTiltTransform  = $script:Window.FindName("PetTiltTransform")
$PetBobTransform   = $script:Window.FindName("PetBobTransform")
$FxCanvas          = $script:Window.FindName("FxCanvas")
$DeltaFloatText    = $script:Window.FindName("DeltaFloatText")
$ZzzText           = $script:Window.FindName("ZzzText")
$ZzzTransform      = $script:Window.FindName("ZzzTransform")
$QuotaWidget       = $script:Window.FindName("QuotaWidget")
$QuotaDot          = $script:Window.FindName("QuotaDot")
$PctLabel          = $script:Window.FindName("PctLabel")
$ResetLabel        = $script:Window.FindName("ResetLabel")
$BarFillCol        = $script:Window.FindName("BarFillCol")
$BarEmptyCol       = $script:Window.FindName("BarEmptyCol")
$BarFill           = $script:Window.FindName("BarFill")
$DetailRow         = $script:Window.FindName("DetailRow")
$UsedTokensLabel   = $script:Window.FindName("UsedTokensLabel")
$RemTokensLabel    = $script:Window.FindName("RemTokensLabel")

# --- Native Engine Instance ---
$script:Engine = New-Object PetNativeEngine
$script:Engine.Win           = $script:Window
$script:Engine.FlipTransform = $PetFlipTransform
$script:Engine.SquashTransform = $PetSquashTransform
$script:Engine.TiltTransform = $PetTiltTransform
$script:Engine.BobTransform  = $PetBobTransform
$script:Engine.FxCanvas      = $FxCanvas
$script:Engine.ZzzText       = $ZzzText
$script:Engine.ZzzTransform  = $ZzzTransform
$script:Engine.DeltaText     = $DeltaFloatText
$script:Engine.BubbleBorder  = $BubbleBorder
$script:Engine.SoundEnabled  = $script:State.sound
$script:Engine.WalkEnabled   = $script:State.walk
$script:Engine.PhysicsEnabled = $script:State.physics
$script:Engine.ConfigurePoller($BrainDir, $LsAddress, $CsrfToken)

# --- Drawing Helpers ---
$script:BrushConverter = New-Object System.Windows.Media.BrushConverter
function Brush([string]$hex) { return $script:BrushConverter.ConvertFromString($hex) }

function Add-Ellipse($canvas, $x, $y, $w, $h, $fill, $stroke = $null, $strokeW = 0, $opacity = 1.0) {
    $el = New-Object System.Windows.Shapes.Ellipse
    $el.Width = $w; $el.Height = $h; $el.Fill = Brush $fill
    if ($stroke) { $el.Stroke = Brush $stroke; $el.StrokeThickness = $strokeW }
    $el.Opacity = $opacity
    [System.Windows.Controls.Canvas]::SetLeft($el, $x)
    [System.Windows.Controls.Canvas]::SetTop($el, $y)
    [void]$canvas.Children.Add($el)
    return $el
}

function Add-Rect($canvas, $x, $y, $w, $h, $rx, $fill, $stroke = $null, $strokeW = 0, $opacity = 1.0) {
    $r = New-Object System.Windows.Shapes.Rectangle
    $r.Width = $w; $r.Height = $h; $r.RadiusX = $rx; $r.RadiusY = $rx; $r.Fill = Brush $fill
    if ($stroke) { $r.Stroke = Brush $stroke; $r.StrokeThickness = $strokeW }
    $r.Opacity = $opacity
    [System.Windows.Controls.Canvas]::SetLeft($r, $x)
    [System.Windows.Controls.Canvas]::SetTop($r, $y)
    [void]$canvas.Children.Add($r)
    return $r
}

function Add-Path($canvas, [string]$data, $fill = $null, $stroke = $null, $strokeW = 2.5, $opacity = 1.0) {
    $p = New-Object System.Windows.Shapes.Path
    $p.Data = [System.Windows.Media.Geometry]::Parse($data)
    if ($fill) { $p.Fill = Brush $fill }
    if ($stroke) {
        $p.Stroke = Brush $stroke; $p.StrokeThickness = $strokeW
        $p.StrokeStartLineCap = [System.Windows.Media.PenLineCap]::Round
        $p.StrokeEndLineCap = [System.Windows.Media.PenLineCap]::Round
        $p.StrokeLineJoin = [System.Windows.Media.PenLineJoin]::Round
    }
    $p.Opacity = $opacity
    [void]$canvas.Children.Add($p)
    return $p
}

$script:EyesNormal   = @()
$script:EyesBlink    = @()
$script:EyesHappy    = @()
$script:EyesPanic    = @()
$script:EyesAngry    = @()
$script:EyesScared   = @()
$script:SparkleGroup = @()
$script:SweatDrop    = $null

function Draw-Accessory([string]$accId, [string]$petId) {
    if ($accId -eq "ninguno") { return }
    if ($petId -eq "gaturro") {
        switch ($accId) {
            "lentes" {
                # Aligned directly over Gaturro PNG's giant eyes & pupils (y = 33..51)
                Add-Rect $PetCanvas 43 34 25 16 5 "#111827" "#E2E8F0" 1.8 | Out-Null
                Add-Rect $PetCanvas 72 34 25 16 5 "#111827" "#E2E8F0" 1.8 | Out-Null
                Add-Path $PetCanvas "M 68 40 L 72 40 M 36 39 L 43 40 M 97 40 L 104 39" $null "#E2E8F0" 2.2 | Out-Null
                Add-Path $PetCanvas "M 47 47 L 55 37 M 76 47 L 84 37" $null "#77FFFFFF" 2.2 | Out-Null
            }
            "corona" {
                # Perched cleanly right above Gaturro PNG's big eyes (y = 1..18)
                Add-Path $PetCanvas "M 52 18 L 49 4 L 60 11 L 70 1 L 80 11 L 91 4 L 88 18 Z" "#FACC15" "#713F12" 2.0 | Out-Null
                Add-Ellipse $PetCanvas 66 9 7 7 "#EF4444" "#713F12" 1.1 | Out-Null
                Add-Ellipse $PetCanvas 55 11 5 5 "#38BDF8" "#713F12" 1.0 | Out-Null
                Add-Ellipse $PetCanvas 80 11 5 5 "#38BDF8" "#713F12" 1.0 | Out-Null
            }
            "audifonos" {
                # Arching cleanly over the eyes with earcups on Gaturro PNG's orange ears (y = 33..50)
                Add-Path $PetCanvas "M 39 40 C 39 4 101 4 101 40" $null "#334155" 4.2 | Out-Null
                Add-Path $PetCanvas "M 39 40 C 39 4 101 4 101 40" $null "#38BDF8" 1.6 | Out-Null
                Add-Rect $PetCanvas 32 33 11 18 5 "#1E293B" "#38BDF8" 1.9 | Out-Null
                Add-Rect $PetCanvas 97 33 11 18 5 "#1E293B" "#38BDF8" 1.9 | Out-Null
            }
            "gorrito" {
                # Party hat resting right above the eyes
                Add-Path $PetCanvas "M 56 18 L 70 -2 L 84 18 Z" "#EC4899" "#831843" 2.0 | Out-Null
                Add-Path $PetCanvas "M 60 12 L 80 12 M 64 6 L 76 6" $null "#FDE047" 2.2 | Out-Null
                Add-Ellipse $PetCanvas 65 -6 10 10 "#38BDF8" "#0369A1" 1.6 | Out-Null
            }
        }
        return
    }

    $hatY = if ($petId -eq "fantasma") { -10 } elseif ($petId -eq "capibara") { -2 } else { 0 }
    switch ($accId) {
        "lentes" {
            Add-Rect $PetCanvas 39 54 27 16 4 "#111827" "#E2E8F0" 1.8 | Out-Null
            Add-Rect $PetCanvas 74 54 27 16 4 "#111827" "#E2E8F0" 1.8 | Out-Null
            Add-Path $PetCanvas "M 66 59 L 74 59 M 28 58 L 39 59 M 101 59 L 112 58" $null "#E2E8F0" 2.2 | Out-Null
            Add-Path $PetCanvas "M 43 66 L 51 57 M 78 66 L 86 57" $null "#77FFFFFF" 2.2 | Out-Null
        }
        "corona" {
            $y = 14 + $hatY
            Add-Path $PetCanvas "M 48 $($y+22) L 44 $($y+4) L 58 $($y+13) L 70 $($y) L 82 $($y+13) L 96 $($y+4) L 92 $($y+22) Z" "#FACC15" "#854D0E" 2.2 | Out-Null
            Add-Ellipse $PetCanvas 66 ($y+11) 8 8 "#EF4444" "#854D0E" 1.2 | Out-Null
            Add-Ellipse $PetCanvas 52 ($y+13) 6 6 "#38BDF8" "#854D0E" 1.0 | Out-Null
            Add-Ellipse $PetCanvas 82 ($y+13) 6 6 "#38BDF8" "#854D0E" 1.0 | Out-Null
        }
        "audifonos" {
            Add-Path $PetCanvas "M 24 68 C 22 24 118 24 116 68" $null "#334155" 5.5 | Out-Null
            Add-Path $PetCanvas "M 24 68 C 22 24 118 24 116 68" $null "#38BDF8" 2.0 | Out-Null
            Add-Rect $PetCanvas 14 54 14 28 6 "#1E293B" "#38BDF8" 2.2 | Out-Null
            Add-Rect $PetCanvas 112 54 14 28 6 "#1E293B" "#38BDF8" 2.2 | Out-Null
        }
        "gorrito" {
            $y = 6 + $hatY
            Add-Path $PetCanvas "M 50 $($y+30) L 70 $($y) L 90 $($y+30) Z" "#EC4899" "#831843" 2.2 | Out-Null
            Add-Path $PetCanvas "M 56 $($y+21) L 84 $($y+21) M 62 $($y+12) L 78 $($y+12)" $null "#FDE047" 2.5 | Out-Null
            Add-Ellipse $PetCanvas 64 ($y-6) 12 12 "#38BDF8" "#0369A1" 1.8 | Out-Null
        }
    }
}

function Draw-Mascot([string]$petId) {
    $PetCanvas.Children.Clear()
    $script:EyesNormal   = @()
    $script:EyesBlink    = @()
    $script:EyesHappy    = @()
    $script:EyesPanic    = @()
    $script:EyesAngry    = @()
    $script:EyesScared   = @()
    $script:SparkleGroup = @()
    $script:SweatDrop    = $null
    $script:Engine.ExtraAnimEl = $null
    $script:Engine.CurrentPetId = $petId

    $leftT  = New-Object System.Windows.Media.TranslateTransform
    $rightT = New-Object System.Windows.Media.TranslateTransform
    $lArmT  = New-Object System.Windows.Media.RotateTransform
    $rArmT  = New-Object System.Windows.Media.RotateTransform
    $tailT  = New-Object System.Windows.Media.RotateTransform
    $script:Engine.LeftLimbTransform   = $leftT
    $script:Engine.RightLimbTransform  = $rightT
    $script:Engine.LeftArmTransform    = $lArmT
    $script:Engine.RightArmTransform   = $rArmT
    $script:Engine.TailRotateTransform = $tailT

    # Fiery aura BEHIND the mascot (shown when tokens are spent!)
    $fireCanvas = New-Object System.Windows.Controls.Canvas
    $fireCanvas.Width = 140; $fireCanvas.Height = 140
    $fireScale = New-Object System.Windows.Media.ScaleTransform(1, 1, 70, 122)
    $fireCanvas.RenderTransform = $fireScale
    $fireCanvas.Visibility = [System.Windows.Visibility]::Collapsed
    # Outer red-orange roaring flames
    Add-Path $fireCanvas "M 22 118 C 6 88 20 52 38 28 C 36 48 48 42 54 12 C 62 32 72 22 76 4 C 86 28 96 20 98 38 C 110 34 124 62 118 118 Z" "#DC2626" "#991B1B" 1.5 0.90 | Out-Null
    # Mid orange flames
    Add-Path $fireCanvas "M 32 118 C 20 94 30 62 46 42 C 48 56 58 48 66 24 C 74 44 82 36 86 48 C 98 46 112 72 108 118 Z" "#F97316" $null 0 0.92 | Out-Null
    # Hot yellow inner core
    Add-Path $fireCanvas "M 44 118 C 36 98 46 74 58 58 C 62 68 68 62 72 44 C 78 60 88 60 94 78 C 98 92 98 106 94 118 Z" "#FDE047" $null 0 0.88 | Out-Null
    [void]$PetCanvas.Children.Add($fireCanvas)
    $script:Engine.FireElement = $fireCanvas
    $script:Engine.FireScaleTransform = $fireScale

    switch ($petId) {
        "gato" {
            $tail = Add-Path $PetCanvas "M 102 104 Q 128 96 124 72 Q 122 62 114 66" $null "#FF9F5A" 9
            $tailT.CenterX = 102; $tailT.CenterY = 104
            $tail.RenderTransform = $tailT
            $script:Engine.ExtraAnimEl = $tail
            Add-Path $PetCanvas "M 32 52 L 38 18 L 60 40 Z" "#FF9F5A" "#2D1B3D" 3 | Out-Null
            Add-Path $PetCanvas "M 108 52 L 102 18 L 80 40 Z" "#FF9F5A" "#2D1B3D" 3 | Out-Null
            Add-Path $PetCanvas "M 38 46 L 42 27 L 54 40 Z" "#FFD1DC" | Out-Null
            Add-Path $PetCanvas "M 102 46 L 98 27 L 86 40 Z" "#FFD1DC" | Out-Null
            Add-Rect $PetCanvas 24 38 92 82 38 "#FF9F5A" "#2D1B3D" 3 | Out-Null
            Add-Ellipse $PetCanvas 42 78 56 36 "#FFF3E0" | Out-Null
            Add-Path $PetCanvas "M 64 41 L 64 51 M 70 40 L 70 53 M 76 41 L 76 51" $null "#D96B27" 3 | Out-Null
            Add-Ellipse $PetCanvas 32 72 13 8 "#FF6B8B" $null 0 0.55 | Out-Null
            Add-Ellipse $PetCanvas 95 72 13 8 "#FF6B8B" $null 0 0.55 | Out-Null
            Add-Path $PetCanvas "M 14 68 L 30 70 M 14 76 L 30 75 M 110 70 L 126 68 M 110 75 L 126 76" $null "#2D1B3D" 2.2 | Out-Null
            Add-Path $PetCanvas "M 66 72 L 74 72 L 70 76 Z" "#FF6B8B" | Out-Null
            Add-Path $PetCanvas "M 62 77 Q 66 82 70 77 Q 74 82 78 77" $null "#2D1B3D" 2.6 | Out-Null
            $lp = Add-Ellipse $PetCanvas 42 110 18 12 "#FFF3E0" "#2D1B3D" 2.5
            $rp = Add-Ellipse $PetCanvas 80 110 18 12 "#FFF3E0" "#2D1B3D" 2.5
            $lp.RenderTransform = $leftT; $rp.RenderTransform = $rightT
            $script:EyesNormal += Add-Ellipse $PetCanvas 46 60 11 11 "#2D1B3D"
            $script:EyesNormal += Add-Ellipse $PetCanvas 83 60 11 11 "#2D1B3D"
            $script:EyesNormal += Add-Ellipse $PetCanvas 48 62 4 4 "#FFFFFF"
            $script:EyesNormal += Add-Ellipse $PetCanvas 85 62 4 4 "#FFFFFF"
            $script:EyesBlink  += Add-Path $PetCanvas "M 45 66 L 57 66 M 82 66 L 94 66" $null "#2D1B3D" 3
            $script:EyesHappy  += Add-Path $PetCanvas "M 45 68 Q 51 59 57 68 M 82 68 Q 88 59 94 68" $null "#2D1B3D" 3
            $script:EyesPanic  += Add-Path $PetCanvas "M 45 61 L 56 66 L 45 70 M 94 61 L 83 66 L 94 70" $null "#2D1B3D" 2.8
        }
        "robot" {
            $ant = Add-Path $PetCanvas "M 70 36 L 70 18" $null "#64748B" 4
            $tailT.CenterX = 70; $tailT.CenterY = 36
            $ant.RenderTransform = $tailT
            $orb = Add-Ellipse $PetCanvas 62 10 16 16 "#00F5D4" "#0F172A" 2.5
            $orb.RenderTransform = $tailT
            $script:Engine.ExtraAnimEl = $orb
            Add-Rect $PetCanvas 16 62 12 24 5 "#00D2D3" "#0F172A" 2.5 | Out-Null
            Add-Rect $PetCanvas 112 62 12 24 5 "#00D2D3" "#0F172A" 2.5 | Out-Null
            Add-Rect $PetCanvas 24 34 92 78 24 "#E2F1F8" "#0F172A" 3 | Out-Null
            Add-Rect $PetCanvas 34 46 72 44 14 "#111827" "#00D2D3" 2 | Out-Null
            Add-Rect $PetCanvas 48 96 44 10 5 "#1E293B" | Out-Null
            Add-Ellipse $PetCanvas 54 98 6 6 "#38BDF8" | Out-Null
            Add-Ellipse $PetCanvas 67 98 6 6 "#34D399" | Out-Null
            Add-Ellipse $PetCanvas 80 98 6 6 "#F472B6" | Out-Null
            $lp = Add-Rect $PetCanvas 42 110 18 11 5 "#94A3B8" "#0F172A" 2.5
            $rp = Add-Rect $PetCanvas 80 110 18 11 5 "#94A3B8" "#0F172A" 2.5
            $lp.RenderTransform = $leftT; $rp.RenderTransform = $rightT
            Add-Path $PetCanvas "M 62 77 Q 70 83 78 77" $null "#00F5D4" 2.5 | Out-Null
            $script:EyesNormal += Add-Rect $PetCanvas 47 58 13 13 6 "#00F5D4"
            $script:EyesNormal += Add-Rect $PetCanvas 80 58 13 13 6 "#00F5D4"
            $script:EyesNormal += Add-Ellipse $PetCanvas 50 60 4 4 "#FFFFFF"
            $script:EyesNormal += Add-Ellipse $PetCanvas 83 60 4 4 "#FFFFFF"
            $script:EyesBlink  += Add-Path $PetCanvas "M 46 65 L 60 65 M 79 65 L 93 65" $null "#00F5D4" 3.2
            $script:EyesHappy  += Add-Path $PetCanvas "M 46 67 Q 53 57 60 67 M 79 67 Q 86 57 93 67" $null "#34D399" 3.2
            $script:EyesPanic  += Add-Path $PetCanvas "M 47 60 L 58 65 L 47 70 M 92 60 L 81 65 L 92 70" $null "#F87171" 3.0
        }
        "fantasma" {
            Add-Ellipse $PetCanvas 22 24 96 96 "#33B39DDB" | Out-Null
            Add-Path $PetCanvas "M 30 74 C 30 34 46 22 70 22 C 94 22 110 34 110 74 L 110 108 Q 100 120 90 108 Q 80 98 70 108 Q 60 120 50 108 Q 40 98 30 108 Z" "#F3E8FF" "#5B21B6" 3 | Out-Null
            $la = Add-Path $PetCanvas "M 30 72 Q 16 68 20 80 Q 24 88 32 84" "#F3E8FF" "#5B21B6" 2.8
            $ra = Add-Path $PetCanvas "M 110 72 Q 124 68 120 80 Q 116 88 108 84" "#F3E8FF" "#5B21B6" 2.8
            $la.RenderTransform = $leftT; $ra.RenderTransform = $rightT
            $star = Add-Path $PetCanvas "M 116 32 L 118 37 L 123 39 L 118 41 L 116 46 L 114 41 L 109 39 L 114 37 Z" "#FDE047"
            $tailT.CenterX = 116; $tailT.CenterY = 39
            $star.RenderTransform = $tailT
            $script:Engine.ExtraAnimEl = $star
            Add-Ellipse $PetCanvas 38 72 13 8 "#F472B6" $null 0 0.55 | Out-Null
            Add-Ellipse $PetCanvas 89 72 13 8 "#F472B6" $null 0 0.55 | Out-Null
            Add-Path $PetCanvas "M 64 74 Q 70 81 76 74" $null "#4C1D95" 2.8 | Out-Null
            $script:EyesNormal += Add-Ellipse $PetCanvas 48 56 12 14 "#3B0764"
            $script:EyesNormal += Add-Ellipse $PetCanvas 80 56 12 14 "#3B0764"
            $script:EyesNormal += Add-Ellipse $PetCanvas 51 59 4.5 4.5 "#FFFFFF"
            $script:EyesNormal += Add-Ellipse $PetCanvas 83 59 4.5 4.5 "#FFFFFF"
            $script:EyesBlink  += Add-Path $PetCanvas "M 48 64 L 60 64 M 80 64 L 92 64" $null "#3B0764" 3
            $script:EyesHappy  += Add-Path $PetCanvas "M 47 66 Q 54 56 61 66 M 79 66 Q 86 56 93 66" $null "#3B0764" 3
            $script:EyesPanic  += Add-Path $PetCanvas "M 48 59 L 59 64 L 48 69 M 92 59 L 81 64 L 92 69" $null "#3B0764" 2.8
        }
        "capibara" {
            Add-Ellipse $PetCanvas 30 40 16 16 "#9C6B43" "#3E2723" 2.8 | Out-Null
            Add-Ellipse $PetCanvas 94 40 16 16 "#9C6B43" "#3E2723" 2.8 | Out-Null
            Add-Rect $PetCanvas 22 44 96 74 34 "#B88456" "#3E2723" 3 | Out-Null
            Add-Ellipse $PetCanvas 44 86 52 28 "#D7A97C" | Out-Null
            Add-Rect $PetCanvas 46 66 48 26 12 "#9C6B43" "#3E2723" 2 | Out-Null
            Add-Path $PetCanvas "M 64 72 L 76 72 M 70 72 L 70 80 M 64 81 Q 70 85 76 81" $null "#3E2723" 2.5 | Out-Null
            Add-Ellipse $PetCanvas 30 74 12 7 "#FF8A80" $null 0 0.55 | Out-Null
            Add-Ellipse $PetCanvas 98 74 12 7 "#FF8A80" $null 0 0.55 | Out-Null
            $lp = Add-Ellipse $PetCanvas 38 110 18 11 "#8D5E3C" "#3E2723" 2.5
            $rp = Add-Ellipse $PetCanvas 84 110 18 11 "#8D5E3C" "#3E2723" 2.5
            $lp.RenderTransform = $leftT; $rp.RenderTransform = $rightT
            if ($script:State.accessory -eq "ninguno" -or $script:State.accessory -eq "lentes") {
                $tailT.CenterX = 70; $tailT.CenterY = 44
                $or = Add-Ellipse $PetCanvas 57 22 26 24 "#FF8C00" "#5D2E0C" 2.5
                $or.RenderTransform = $tailT
                $script:Engine.ExtraAnimEl = $or
                $hi = Add-Ellipse $PetCanvas 62 26 7 5 "#FFB74D"
                $hi.RenderTransform = $tailT
                $lf = Add-Path $PetCanvas "M 70 23 Q 78 13 84 18 Q 78 24 70 23 Z" "#4CAF50" "#1B5E20" 1.8
                $lf.RenderTransform = $tailT
            }
            $script:EyesNormal += Add-Path $PetCanvas "M 42 60 L 56 60 M 84 60 L 98 60" $null "#3E2723" 3.2
            $script:EyesNormal += Add-Ellipse $PetCanvas 46 60 6 5 "#3E2723"
            $script:EyesNormal += Add-Ellipse $PetCanvas 88 60 6 5 "#3E2723"
            $script:EyesBlink  += Add-Path $PetCanvas "M 42 62 L 56 62 M 84 62 L 98 62" $null "#3E2723" 3
            $script:EyesHappy  += Add-Path $PetCanvas "M 42 64 Q 49 55 56 64 M 84 64 Q 91 55 98 64" $null "#3E2723" 3
            $script:EyesPanic  += Add-Path $PetCanvas "M 43 57 L 54 61 L 43 65 M 97 57 L 86 61 L 97 65" $null "#3E2723" 2.8
        }
        "ajolote" {
            Add-Path $PetCanvas "M 28 52 Q 8 40 12 32 Q 20 34 32 46" "#FF5C93" "#6B1D3B" 2.5 | Out-Null
            Add-Path $PetCanvas "M 24 64 Q 4 62 8 54 Q 18 54 28 60" "#FF5C93" "#6B1D3B" 2.5 | Out-Null
            Add-Path $PetCanvas "M 28 76 Q 10 82 14 72 Q 22 70 32 72" "#FF5C93" "#6B1D3B" 2.5 | Out-Null
            Add-Path $PetCanvas "M 112 52 Q 132 40 128 32 Q 120 34 108 46" "#FF5C93" "#6B1D3B" 2.5 | Out-Null
            Add-Path $PetCanvas "M 116 64 Q 136 62 132 54 Q 122 54 112 60" "#FF5C93" "#6B1D3B" 2.5 | Out-Null
            Add-Path $PetCanvas "M 112 76 Q 130 82 126 72 Q 118 70 108 72" "#FF5C93" "#6B1D3B" 2.5 | Out-Null
            $tail = Add-Path $PetCanvas "M 104 102 Q 128 106 124 92 Q 116 86 106 94" "#FFA6C9" "#6B1D3B" 2.5
            $tailT.CenterX = 104; $tailT.CenterY = 98
            $tail.RenderTransform = $tailT
            Add-Rect $PetCanvas 24 38 92 78 38 "#FFB7D5" "#6B1D3B" 3 | Out-Null
            Add-Ellipse $PetCanvas 44 80 52 30 "#FFE4F0" | Out-Null
            $script:Engine.ExtraAnimEl = Add-Ellipse $PetCanvas 106 20 13 13 "#667DD3FC" "#E0F2FE" 1.8
            Add-Ellipse $PetCanvas 34 72 13 8 "#FF6B9D" $null 0 0.55 | Out-Null
            Add-Ellipse $PetCanvas 93 72 13 8 "#FF6B9D" $null 0 0.55 | Out-Null
            Add-Path $PetCanvas "M 54 74 Q 70 84 86 74" $null "#6B1D3B" 2.8 | Out-Null
            $lp = Add-Ellipse $PetCanvas 42 108 16 11 "#FFA6C9" "#6B1D3B" 2.4
            $rp = Add-Ellipse $PetCanvas 82 108 16 11 "#FFA6C9" "#6B1D3B" 2.4
            $lp.RenderTransform = $leftT; $rp.RenderTransform = $rightT
            $script:EyesNormal += Add-Ellipse $PetCanvas 46 58 10 10 "#2D1020"
            $script:EyesNormal += Add-Ellipse $PetCanvas 84 58 10 10 "#2D1020"
            $script:EyesNormal += Add-Ellipse $PetCanvas 48 60 3.5 3.5 "#FFFFFF"
            $script:EyesNormal += Add-Ellipse $PetCanvas 86 60 3.5 3.5 "#FFFFFF"
            $script:EyesBlink  += Add-Path $PetCanvas "M 45 64 L 57 64 M 83 64 L 95 64" $null "#2D1020" 3
            $script:EyesHappy  += Add-Path $PetCanvas "M 45 66 Q 51 57 57 66 M 83 66 Q 89 57 95 66" $null "#2D1020" 3
            $script:EyesPanic  += Add-Path $PetCanvas "M 45 59 L 56 64 L 45 69 M 95 59 L 84 64 L 95 69" $null "#2D1020" 2.8
        }
    }

    Draw-Accessory $script:State.accessory $petId

    # Angry eyebrows & fierce eyes overlay (works for ALL pets including Gaturro PNG!)
    $ay = if ($petId -eq "gaturro") { 24 } else { 52 }
    $script:EyesAngry += Add-Path $PetCanvas "M 42 $($ay) L 64 $($ay+9) M 98 $($ay) L 76 $($ay+9)" $null "#DC2626" 4.2
    $script:EyesAngry += Add-Path $PetCanvas "M 42 $($ay) L 64 $($ay+9) M 98 $($ay) L 76 $($ay+9)" $null "#111827" 2.0
    if ($petId -ne "gaturro") {
        $script:EyesAngry += Add-Ellipse $PetCanvas 48 ($ay+9) 9 9 "#DC2626" "#111827" 1.5
        $script:EyesAngry += Add-Ellipse $PetCanvas 83 ($ay+9) 9 9 "#DC2626" "#111827" 1.5
        $script:EyesAngry += Add-Ellipse $PetCanvas 51 ($ay+12) 3 3 "#FDE047"
        $script:EyesAngry += Add-Ellipse $PetCanvas 86 ($ay+12) 3 3 "#FDE047"
    }

    # Scared face overlay when thrown! (Wide eyes + tiny pupils + open screaming 'O' mouth + shock lines)
    $sy = if ($petId -eq "gaturro") { 30 } else { 54 }
    if ($petId -ne "gaturro") {
        $script:EyesScared += Add-Ellipse $PetCanvas 43 $sy 16 18 "#FFFFFF" "#111827" 2.2
        $script:EyesScared += Add-Ellipse $PetCanvas 81 $sy 16 18 "#FFFFFF" "#111827" 2.2
        $script:EyesScared += Add-Ellipse $PetCanvas 49 ($sy+7) 4.5 4.5 "#111827"
        $script:EyesScared += Add-Ellipse $PetCanvas 87 ($sy+7) 4.5 4.5 "#111827"
    }
    # Open screaming mouth 'O'
    $my = if ($petId -eq "gaturro") { 68 } else { 76 }
    $script:EyesScared += Add-Ellipse $PetCanvas 63 $my 14 15 "#7F1D1D" "#111827" 2.0
    $script:EyesScared += Add-Ellipse $PetCanvas 67 ($my+8) 6 5 "#FB7185"
    # Shock/panic lines around head
    $script:EyesScared += Add-Path $PetCanvas "M 12 30 L 22 36 M 10 42 L 20 44 M 128 30 L 118 36 M 130 42 L 120 44" $null "#38BDF8" 2.6

    $script:SweatDrop = Add-Path $PetCanvas "M 104 42 Q 110 52 104 56 Q 98 52 104 42 Z" "#38BDF8" "#0284C7" 1.5
    $script:SweatDrop.Visibility = [System.Windows.Visibility]::Collapsed

    $script:SparkleGroup += Add-Path $PetCanvas "M 18 22 L 20 27 L 25 29 L 20 31 L 18 36 L 16 31 L 11 29 L 16 27 Z" "#FDE047"
    $script:SparkleGroup += Add-Path $PetCanvas "M 122 18 L 123.5 22 L 127.5 23.5 L 123.5 25 L 122 29 L 120.5 25 L 116.5 23.5 L 120.5 22 Z" "#38BDF8"
    foreach ($sp in $script:SparkleGroup) { $sp.Visibility = [System.Windows.Visibility]::Collapsed }
    Apply-Mood "normal"
}

function Apply-Mood([string]$mood) {
    foreach ($e in $script:EyesNormal) { $e.Visibility = if ($mood -eq "normal") { "Visible" } else { "Collapsed" } }
    foreach ($e in $script:EyesBlink)  { $e.Visibility = if ($mood -eq "blink")  { "Visible" } else { "Collapsed" } }
    foreach ($e in $script:EyesHappy)  { $e.Visibility = if ($mood -eq "happy")  { "Visible" } else { "Collapsed" } }
    foreach ($e in $script:EyesPanic)  { $e.Visibility = if ($mood -eq "panic")  { "Visible" } else { "Collapsed" } }
    foreach ($e in $script:EyesAngry)  { $e.Visibility = if ($mood -eq "angry")  { "Visible" } else { "Collapsed" } }
    foreach ($e in $script:EyesScared) { $e.Visibility = if ($mood -eq "scared") { "Visible" } else { "Collapsed" } }
    foreach ($sp in $script:SparkleGroup) { $sp.Visibility = if ($mood -eq "happy") { "Visible" } else { "Collapsed" } }
}

$script:ConfettiColors = @("#F472B6", "#38BDF8", "#FACC15", "#34D399", "#A78BFA", "#FB923C")
function Spawn-Confetti([string]$msg = "") {
    Play-Sfx "celebrate"
    $script:Engine.TriggerHappy(2.5, -280)
    if ($msg) { $BubbleText.Text = $msg; $script:Engine.ShowBubble(3.2) }
    for ($i = 0; $i -lt 16; $i++) {
        $col = $script:ConfettiColors[$i % $script:ConfettiColors.Count]
        $rect = Add-Rect $FxCanvas 66 56 7 5 1 $col
        $angle = (Get-Random -Minimum 0 -Maximum 360) * [Math]::PI / 180.0
        $speed = Get-Random -Minimum 90 -Maximum 220
        $script:Engine.AddConfettiParticle($rect, 66.0, 56.0, [Math]::Cos($angle) * $speed, [Math]::Sin($angle) * $speed - 140.0, 1.5)
    }
}

function Apply-Scale([double]$newScale) {
    $clamped = [Math]::Max(0.55, [Math]::Min(2.20, [Math]::Round($newScale, 2)))
    $script:State.scale = $clamped
    $PetScaleTransform.ScaleX = $clamped
    $PetScaleTransform.ScaleY = $clamped
    Save-State
}

function Apply-UsageVisibility {
    $QuotaWidget.Visibility = if ($script:State.hideHud) { [System.Windows.Visibility]::Collapsed } else { [System.Windows.Visibility]::Visible }
    $DetailRow.Visibility = if ($script:State.showUsage) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
}

function Switch-Pet([string]$petId, [bool]$playSound = $true) {
    if ($script:PetOrder -notcontains $petId) { return }
    $script:State.pet = $petId
    Draw-Mascot $petId
    if ($playSound) {
        Play-Sfx $petId
        $meta = $script:PetMeta[$petId]
        $BubbleText.Text = $meta.Phrases[(Get-Random -Maximum $meta.Phrases.Count)]
        $script:Engine.ShowBubble(2.6)
        $script:Engine.TriggerHappy(1.5, -220)
    }
    Save-State
}

function Switch-Accessory([string]$accId) {
    if ($script:AccOrder -notcontains $accId) { return }
    $script:State.accessory = $accId
    Draw-Mascot $script:State.pet
    Play-Sfx "switch"
    $BubbleText.Text = $script:AccNames[$accId]
    $script:Engine.ShowBubble(2.0)
    $script:Engine.TriggerHappy(1.2, -180)
    Save-State
}

# Wire C# Engine Callbacks
$script:Engine.OnMoodChange = [Action[string]]{ param($m) Apply-Mood $m }
$script:Engine.OnSaveState  = [Action]{ Save-State }
$script:Engine.OnPetClick   = [Action]{
    Play-Sfx $script:State.pet
    $script:Engine.TriggerHappy(1.8, -260)
    $meta = $script:PetMeta[$script:State.pet]
    $BubbleText.Text = $meta.Phrases[(Get-Random -Maximum $meta.Phrases.Count)]
    $script:Engine.ShowBubble(2.6)
}
$script:Engine.OnDoubleClick = [Action]{ Spawn-Confetti (U "\u00A1Fiesta de tokens!") }
$script:ScaredPhrases = @(
    (U "\u00A1AAAAAH!"),
    (U "\u00A1Auxiliooo!"),
    (U "\u00A1Me mareooo!"),
    (U "\u00A1Despaciooo!")
)
$script:Engine.OnThrowStart = [Action]{
    $BubbleText.Text = $script:ScaredPhrases[(Get-Random -Maximum $script:ScaredPhrases.Count)]
    $script:Engine.ShowBubble(1.4)
}

# --- Modern Glassmorphic Config Window + System Tray Icon (NotifyIcon) ---
$script:MenuWin = $null
$script:MenuPetBtns = @{}
$script:MenuAccBtns = @{}
$script:MenuSizeBtns = @{}
$script:MenuToggles = @{}
$script:TrayIcon = $null

function New-TrayCatIcon {
    $bmp = New-Object System.Drawing.Bitmap(32, 32)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.Clear([System.Drawing.Color]::Transparent)
    $orange = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 255, 159, 90))
    $dark   = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 30, 27, 46))
    $pink   = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 255, 107, 157))
    # Ears
    $g.FillPolygon($orange, @((New-Object System.Drawing.Point(5, 13)), (New-Object System.Drawing.Point(7, 2)), (New-Object System.Drawing.Point(14, 10))))
    $g.FillPolygon($orange, @((New-Object System.Drawing.Point(27, 13)), (New-Object System.Drawing.Point(25, 2)), (New-Object System.Drawing.Point(18, 10))))
    # Head
    $g.FillEllipse($orange, 3, 7, 26, 22)
    # Eyes & nose
    $g.FillEllipse($dark, 9, 15, 4, 4)
    $g.FillEllipse($dark, 19, 15, 4, 4)
    $g.FillEllipse($pink, 14, 19, 4, 3)
    $g.Dispose()
    $hIcon = $bmp.GetHicon()
    $icon = [System.Drawing.Icon]::FromHandle($hIcon)
    return $icon
}

function New-PillButton([string]$label, [string]$tagVal, [scriptblock]$onClick) {
    $b = New-Object System.Windows.Controls.Button
    $b.Content = $label
    $b.Tag = $tagVal
    $b.FontFamily = New-Object System.Windows.Media.FontFamily("Segoe UI")
    $b.FontSize = 11
    $b.BorderThickness = New-Object System.Windows.Thickness(1)
    $b.Padding = New-Object System.Windows.Thickness(8, 4, 8, 4)
    $b.Margin = New-Object System.Windows.Thickness(2)
    $b.Cursor = [System.Windows.Input.Cursors]::Hand

    [xml]$tplXml = @"
<ControlTemplate xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" TargetType="Button">
    <Border x:Name="Bd" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="8" Padding="{TemplateBinding Padding}">
        <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
    </Border>
    <ControlTemplate.Triggers>
        <Trigger Property="IsMouseOver" Value="True">
            <Setter TargetName="Bd" Property="Opacity" Value="0.88"/>
        </Trigger>
    </ControlTemplate.Triggers>
</ControlTemplate>
"@
    $b.Template = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $tplXml))
    $b.Add_Click($onClick)
    return $b
}

function Set-PillStyle($btn, [bool]$active, [string]$activeBg) {
    $btn.FontWeight  = if ($active) { [System.Windows.FontWeights]::Bold } else { [System.Windows.FontWeights]::SemiBold }
    $btn.Foreground  = if ($active) { Brush "#FFFFFF" } else { Brush "#CBD5E1" }
    $btn.Background  = if ($active) { Brush $activeBg } else { Brush "#1E293B" }
    $btn.BorderBrush = if ($active) { Brush "#66FFFFFF" } else { Brush "#22FFFFFF" }
}

function New-ToggleRow([string]$key, [string]$label, [scriptblock]$onToggle) {
    $b = New-Object System.Windows.Controls.Button
    $b.Tag = $key
    $b.Cursor = [System.Windows.Input.Cursors]::Hand
    $b.Margin = New-Object System.Windows.Thickness(0, 2, 0, 2)
    $b.Background = Brush "#162033"
    $b.BorderThickness = New-Object System.Windows.Thickness(0)
    $b.HorizontalContentAlignment = [System.Windows.HorizontalAlignment]::Stretch

    [xml]$tplXml = @"
<ControlTemplate xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" TargetType="Button">
    <Border x:Name="Bd" Background="{TemplateBinding Background}" CornerRadius="8" Padding="9,5">
        <ContentPresenter HorizontalAlignment="Stretch" VerticalAlignment="Center"/>
    </Border>
    <ControlTemplate.Triggers>
        <Trigger Property="IsMouseOver" Value="True">
            <Setter TargetName="Bd" Property="Background" Value="#1E2D47"/>
        </Trigger>
    </ControlTemplate.Triggers>
</ControlTemplate>
"@
    $b.Template = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $tplXml))

    $g = New-Object System.Windows.Controls.Grid
    $c1 = New-Object System.Windows.Controls.ColumnDefinition; $c1.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $c2 = New-Object System.Windows.Controls.ColumnDefinition; $c2.Width = [System.Windows.GridLength]::Auto
    [void]$g.ColumnDefinitions.Add($c1); [void]$g.ColumnDefinitions.Add($c2)

    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.Text = $label; $tb.Foreground = Brush "#E2E8F0"; $tb.FontFamily = New-Object System.Windows.Media.FontFamily("Segoe UI")
    $tb.FontSize = 11.5; $tb.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
    [void]$g.Children.Add($tb)

    $badge = New-Object System.Windows.Controls.Border
    $badge.CornerRadius = New-Object System.Windows.CornerRadius(9)
    $badge.Padding = New-Object System.Windows.Thickness(7, 1.5, 7, 1.5)
    [System.Windows.Controls.Grid]::SetColumn($badge, 1)

    $bt = New-Object System.Windows.Controls.TextBlock
    $bt.FontFamily = New-Object System.Windows.Media.FontFamily("Segoe UI")
    $bt.FontSize = 9.5; $bt.FontWeight = [System.Windows.FontWeights]::Bold
    $badge.Child = $bt
    [void]$g.Children.Add($badge)

    $b.Content = $g
    $b.Add_Click($onToggle)
    $script:MenuToggles[$key] = @{ Badge = $badge; Text = $bt }
    return $b
}

function Update-MenuStyles {
    foreach ($id in $script:MenuPetBtns.Keys) {
        Set-PillStyle $script:MenuPetBtns[$id] ($script:State.pet -eq $id) "#0284C7"
    }
    foreach ($aid in $script:MenuAccBtns.Keys) {
        Set-PillStyle $script:MenuAccBtns[$aid] ($script:State.accessory -eq $aid) "#7C3AED"
    }
    foreach ($sk in $script:MenuSizeBtns.Keys) {
        $v = [double]$sk
        Set-PillStyle $script:MenuSizeBtns[$sk] ([Math]::Abs($script:State.scale - $v) -lt 0.08) "#0D9488"
    }
    $tMap = @{
        "walk"    = [bool]$script:State.walk
        "physics" = [bool]$script:State.physics
        "hideHud" = [bool]$script:State.hideHud
        "sound"   = [bool]$script:State.sound
        "topmost" = [bool]$script:State.topmost
    }
    foreach ($k in $tMap.Keys) {
        if ($script:MenuToggles.ContainsKey($k)) {
            $on = $tMap[$k]
            $script:MenuToggles[$k].Badge.Background = if ($on) { Brush "#10B981" } else { Brush "#334155" }
            $script:MenuToggles[$k].Text.Text        = if ($on) { "ON" } else { "OFF" }
            $script:MenuToggles[$k].Text.Foreground  = if ($on) { Brush "#022C22" } else { Brush "#94A3B8" }
        }
    }
}

function Close-PetMenu {
    if ($script:MenuWin) {
        $mw = $script:MenuWin
        $script:MenuWin = $null
        try { $mw.Close() } catch { }
    }
    $script:Engine.MenuOpen = $false
}

function Show-PetMenu {
    Close-PetMenu
    $script:Engine.WakeUp()
    $script:Engine.MenuOpen = $true
    $script:MenuPetBtns = @{}
    $script:MenuAccBtns = @{}
    $script:MenuSizeBtns = @{}
    $script:MenuToggles = @{}

    [xml]$mxaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        WindowStyle="None"
        AllowsTransparency="True"
        Background="Transparent"
        Topmost="True"
        ShowInTaskbar="False"
        SizeToContent="WidthAndHeight"
        ResizeMode="NoResize">
    <Border Background="#F50D1320" BorderBrush="#40FFFFFF" BorderThickness="1" CornerRadius="16" Padding="12" Margin="10" Width="256">
        <Border.Effect>
            <DropShadowEffect Color="#000000" BlurRadius="20" ShadowDepth="5" Opacity="0.6"/>
        </Border.Effect>
        <StackPanel x:Name="MenuStack"/>
    </Border>
</Window>
"@
    $mw = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $mxaml))
    $panel = $mw.FindName("MenuStack")

    # Header (draggable handle to reposition the menu anywhere!)
    $hdr = New-Object System.Windows.Controls.Grid
    $hdr.Background = Brush "#01000000"
    $hdr.Cursor = [System.Windows.Input.Cursors]::SizeAll
    $hdr.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
    $hdr.Add_MouseLeftButtonDown({
        param($s, $e)
        if ($script:MenuWin) {
            try {
                $script:MenuWin.DragMove()
                $script:State.menuLeft = [Math]::Round($script:MenuWin.Left, 1)
                $script:State.menuTop  = [Math]::Round($script:MenuWin.Top, 1)
                Save-State
            } catch { }
        }
    })
    $hc1 = New-Object System.Windows.Controls.ColumnDefinition; $hc1.Width = New-Object System.Windows.GridLength(1, [System.Windows.GridUnitType]::Star)
    $hc2 = New-Object System.Windows.Controls.ColumnDefinition; $hc2.Width = [System.Windows.GridLength]::Auto
    [void]$hdr.ColumnDefinitions.Add($hc1); [void]$hdr.ColumnDefinitions.Add($hc2)

    $title = New-Object System.Windows.Controls.TextBlock
    $title.Text = "Token Pet"; $title.Foreground = Brush "#F8FAFC"
    $title.FontFamily = New-Object System.Windows.Media.FontFamily("Segoe UI")
    $title.FontSize = 13; $title.FontWeight = [System.Windows.FontWeights]::Bold
    $title.VerticalAlignment = [System.Windows.VerticalAlignment]::Center
    [void]$hdr.Children.Add($title)

    $closeX = New-PillButton "X" "close" { Close-PetMenu }
    Set-PillStyle $closeX $false "#334155"
    $closeX.Padding = New-Object System.Windows.Thickness(7, 1, 7, 1)
    [System.Windows.Controls.Grid]::SetColumn($closeX, 1)
    [void]$hdr.Children.Add($closeX)
    [void]$panel.Children.Add($hdr)

    # Section: Mascota
    $s1 = New-Object System.Windows.Controls.TextBlock
    $s1.Text = "MASCOTA"; $s1.Foreground = Brush "#64748B"; $s1.FontSize = 9.5; $s1.FontWeight = [System.Windows.FontWeights]::Bold
    $s1.Margin = New-Object System.Windows.Thickness(2, 0, 0, 4)
    [void]$panel.Children.Add($s1)

    $petGrid = New-Object System.Windows.Controls.Primitives.UniformGrid
    $petGrid.Columns = 3; $petGrid.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
    foreach ($id in $script:PetOrder) {
        $shortName = ($script:PetMeta[$id].Name -split " ")[0]
        $btn = New-PillButton $shortName $id {
            param($s, $e)
            try { Switch-Pet ([string]$s.Tag) $true; Update-MenuStyles } catch { }
        }
        $script:MenuPetBtns[$id] = $btn
        [void]$petGrid.Children.Add($btn)
    }
    [void]$panel.Children.Add($petGrid)

    # Section: Accesorios
    $s2 = New-Object System.Windows.Controls.TextBlock
    $s2.Text = "ACCESORIO"; $s2.Foreground = Brush "#64748B"; $s2.FontSize = 9.5; $s2.FontWeight = [System.Windows.FontWeights]::Bold
    $s2.Margin = New-Object System.Windows.Thickness(2, 0, 0, 4)
    [void]$panel.Children.Add($s2)

    $accWrap = New-Object System.Windows.Controls.WrapPanel
    $accWrap.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
    $accShort = @{ "ninguno" = "Ninguno"; "lentes" = "Lentes"; "corona" = "Corona"; "audifonos" = (U "Aud\u00EDfonos"); "gorrito" = "Gorrito" }
    foreach ($aid in $script:AccOrder) {
        $btn = New-PillButton $accShort[$aid] $aid {
            param($s, $e)
            try { Switch-Accessory ([string]$s.Tag); Update-MenuStyles } catch { }
        }
        $script:MenuAccBtns[$aid] = $btn
        [void]$accWrap.Children.Add($btn)
    }
    [void]$panel.Children.Add($accWrap)

    # Section: Tamaño
    $s3 = New-Object System.Windows.Controls.TextBlock
    $s3.Text = (U "TAMA\u00D1O"); $s3.Foreground = Brush "#64748B"; $s3.FontSize = 9.5; $s3.FontWeight = [System.Windows.FontWeights]::Bold
    $s3.Margin = New-Object System.Windows.Thickness(2, 0, 0, 4)
    [void]$panel.Children.Add($s3)

    $szGrid = New-Object System.Windows.Controls.Primitives.UniformGrid
    $szGrid.Columns = 4; $szGrid.Margin = New-Object System.Windows.Thickness(0, 0, 0, 8)
    foreach ($sz in @(
        @{ Label = "70%";  Val = "0.70" },
        @{ Label = "100%"; Val = "1.00" },
        @{ Label = "135%"; Val = "1.35" },
        @{ Label = "175%"; Val = "1.75" }
    )) {
        $btn = New-PillButton $sz.Label $sz.Val {
            param($s, $e)
            try { Apply-Scale ([double]::Parse([string]$s.Tag, [System.Globalization.CultureInfo]::InvariantCulture)); Play-Sfx "pop"; Update-MenuStyles } catch { }
        }
        $script:MenuSizeBtns[$sz.Val] = $btn
        [void]$szGrid.Children.Add($btn)
    }
    [void]$panel.Children.Add($szGrid)

    # Section: Opciones
    $s4 = New-Object System.Windows.Controls.TextBlock
    $s4.Text = "OPCIONES"; $s4.Foreground = Brush "#64748B"; $s4.FontSize = 9.5; $s4.FontWeight = [System.Windows.FontWeights]::Bold
    $s4.Margin = New-Object System.Windows.Thickness(2, 0, 0, 4)
    [void]$panel.Children.Add($s4)

    $toggleHandler = {
        param($s, $e)
        try {
            $k = [string]$s.Tag
            switch ($k) {
                "walk"    { $script:State.walk = -not $script:State.walk; $script:Engine.WalkEnabled = $script:State.walk; if (-not $script:State.walk) { $script:Engine.WakeUp() }; Play-Sfx "pop" }
                "physics" { $script:State.physics = -not $script:State.physics; $script:Engine.PhysicsEnabled = $script:State.physics; Play-Sfx "pop" }
                "hideHud" { $script:State.hideHud = -not $script:State.hideHud; Apply-UsageVisibility; Play-Sfx "pop" }
                "sound"   { $script:State.sound = -not $script:State.sound; $script:Engine.SoundEnabled = $script:State.sound; if ($script:State.sound) { Play-Sfx "switch" } }
                "topmost" { $script:State.topmost = -not $script:State.topmost; $script:Window.Topmost = $script:State.topmost; Play-Sfx "pop" }
            }
            Save-State
            Update-MenuStyles
        } catch { }
    }

    [void]$panel.Children.Add((New-ToggleRow "walk" (U "Paseo aut\u00F3nomo y siesta") $toggleHandler))
    [void]$panel.Children.Add((New-ToggleRow "physics" (U "F\u00EDsica de rebote") $toggleHandler))
    [void]$panel.Children.Add((New-ToggleRow "hideHud" "Ocultar interfaz" $toggleHandler))
    [void]$panel.Children.Add((New-ToggleRow "sound" "Sonidos" $toggleHandler))
    [void]$panel.Children.Add((New-ToggleRow "topmost" "Siempre encima" $toggleHandler))

    $closeBtn = New-PillButton "Cerrar mascota" "quit" { Close-PetMenu; $script:Window.Close() }
    Set-PillStyle $closeBtn $true "#9F1239"
    $closeBtn.Margin = New-Object System.Windows.Thickness(0, 8, 0, 0)
    $closeBtn.Padding = New-Object System.Windows.Thickness(10, 6, 10, 6)
    [void]$panel.Children.Add($closeBtn)

    Update-MenuStyles

    # Restore saved menu position (clamped inside WorkArea), or default bottom-right above taskbar
    $wa = [System.Windows.SystemParameters]::WorkArea
    if ($script:State.menuLeft -ge 0 -and $script:State.menuTop -ge 0) {
        $mw.Left = [Math]::Max($wa.Left + 6, [Math]::Min($wa.Right - 280, $script:State.menuLeft))
        $mw.Top  = [Math]::Max($wa.Top + 6, [Math]::Min($wa.Bottom - 430, $script:State.menuTop))
    } else {
        $mw.Left = [Math]::Max($wa.Left + 10, $wa.Right - 288)
        $mw.Top  = [Math]::Max($wa.Top + 10, $wa.Bottom - 435)
    }

    $mw.Add_Deactivated({ Close-PetMenu })
    $mw.Add_KeyDown({ param($s,$e) if ($e.Key -eq [System.Windows.Input.Key]::Escape) { Close-PetMenu } })
    $mw.Add_Closed({ $script:Engine.MenuOpen = $false })

    $script:MenuWin = $mw
    $mw.Show()
    [void]$mw.Activate()
}

# Setup Windows System Tray Icon (NotifyIcon)
function Init-TrayIcon {
    $ni = New-Object System.Windows.Forms.NotifyIcon
    $ni.Icon = New-TrayCatIcon
    $ni.Text = "Token Pet (clic para configurar)"
    $ni.Visible = $true

    $trayMenu = New-Object System.Windows.Forms.ContextMenuStrip
    $miOpen = $trayMenu.Items.Add("Configurar Token Pet")
    $miOpen.Add_Click({
        $script:Window.Dispatcher.BeginInvoke([Action]{ try { Show-PetMenu } catch { } }) | Out-Null
    })
    $miQuit = $trayMenu.Items.Add("Cerrar mascota")
    $miQuit.Add_Click({
        $script:Window.Dispatcher.BeginInvoke([Action]{ Close-PetMenu; $script:Window.Close() }) | Out-Null
    })
    $ni.ContextMenuStrip = $trayMenu

    $ni.Add_MouseClick({
        param($s, $e)
        if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) {
            $script:Window.Dispatcher.BeginInvoke([Action]{ try { Show-PetMenu } catch { } }) | Out-Null
        }
    })
    $script:TrayIcon = $ni
}

$script:Window.Add_MouseRightButtonUp({
    param($s, $e)
    $e.Handled = $true
    try { Show-PetMenu } catch { $script:Engine.MenuOpen = $false }
})

# Wire Mouse Events directly to Native C# Engine
$PetStage.Add_MouseLeftButtonDown({ $script:Engine.BeginDrag($PetStage) })
$PetStage.Add_MouseMove({ $script:Engine.MoveDrag() })
$PetStage.Add_MouseLeftButtonUp({ $script:Engine.EndDrag($PetStage) })

$script:Window.Add_MouseWheel({
    param($s, $e)
    $script:Engine.WakeUp()
    $step = if ($e.Delta -gt 0) { 0.10 } else { -0.10 }
    Apply-Scale ($script:State.scale + $step)
    $BubbleText.Text = (U "Tama\u00F1o: ") + [int]($script:State.scale * 100) + "%"
    $script:Engine.ShowBubble(1.2)
    Play-Sfx "pop"
})

$QuotaWidget.Add_MouseLeftButtonUp({
    $script:Engine.WakeUp()
    $script:State.showUsage = -not $script:State.showUsage
    Apply-UsageVisibility
    Play-Sfx "pop"
    Save-State
})

# --- Usage UI Updater (called from background thread via Dispatcher) ---
$script:LastGlobalTokens = -1
$script:PrevRemFraction  = $null

function Format-Tokens([long]$n) {
    if ($n -ge 1000000) { return ("{0:N2}M" -f ($n / 1000000.0)) }
    if ($n -ge 1000)    { return ("{0:N1}K" -f ($n / 1000.0)) }
    return [string]$n
}

function Format-Countdown([TimeSpan]$ts) {
    if ($ts.TotalSeconds -le 0) { return "Reseteando..." }
    $h = [int][Math]::Floor($ts.TotalHours)
    $m = $ts.Minutes
    if ($h -gt 0) { return "Reset ${h}h ${m}m" }
    return "Reset ${m}m"
}

$script:OnUsageSnapshot = [Action[UsageSnapshot]]{
    param($snap)
    $globalTokens = $snap.GlobalTokens
    if ($script:LastGlobalTokens -ge 0 -and $globalTokens -gt $script:LastGlobalTokens) {
        $diff = $globalTokens - $script:LastGlobalTokens
        $script:Engine.ShowDelta("-" + (Format-Tokens $diff))
        $script:Engine.TriggerAngry(2.4)
        Play-Sfx "fire"
    }
    $script:LastGlobalTokens = $globalTokens
    $UsedTokensLabel.Text = Format-Tokens $globalTokens

    if ($snap.HasQuota) {
        $remFrac = [Math]::Max(0.0, [Math]::Min(1.0, $snap.RemainingFraction))
        if ($null -ne $script:PrevRemFraction -and $script:PrevRemFraction -lt 0.90 -and $remFrac -ge 0.98) {
            Spawn-Confetti (U "\u00A1Cuota 100% recargada!")
        }
        $script:PrevRemFraction = $remFrac

        $pct = [Math]::Round($remFrac * 100.0, 1)
        $PctLabel.Text = ("{0:0.0}%" -f $pct)
        $accent = if ($pct -ge 50) { "#34D399" } elseif ($pct -ge 20) { "#FBBF24" } else { "#F87171" }
        $QuotaDot.Fill = Brush $accent
        $BarFill.Background = Brush $accent

        $script:Engine.QuotaState = if ($pct -lt 10) { "panic" } elseif ($pct -lt 30) { "warn" } else { "good" }
        if ($script:SweatDrop) {
            $script:SweatDrop.Visibility = if ($pct -lt 30) { [System.Windows.Visibility]::Visible } else { [System.Windows.Visibility]::Collapsed }
        }

        $BarFillCol.Width  = New-Object System.Windows.GridLength([Math]::Max(0.001, $remFrac), [System.Windows.GridUnitType]::Star)
        $BarEmptyCol.Width = New-Object System.Windows.GridLength([Math]::Max(0.001, 1.0 - $remFrac), [System.Windows.GridUnitType]::Star)

        if ($snap.HasReset) {
            $ResetLabel.Text = Format-Countdown ($snap.ResetUtc - [DateTime]::UtcNow)
        }

        $usedFrac = 1.0 - $remFrac
        if ($usedFrac -gt 0.005 -and $globalTokens -gt 0) {
            $estRem = [long][Math]::Round($globalTokens * ($remFrac / $usedFrac))
            $RemTokensLabel.Text = "~" + (Format-Tokens $estRem)
        } elseif ($remFrac -ge 0.995) {
            $RemTokensLabel.Text = "100% libre"
        } else {
            $RemTokensLabel.Text = "--"
        }
    } else {
        $PctLabel.Text = "Activo"
        $ResetLabel.Text = "Ciclo 5h"
        $RemTokensLabel.Text = "--"
    }
}

$usageTimer = New-Object System.Windows.Threading.DispatcherTimer
$usageTimer.Interval = [TimeSpan]::FromMilliseconds(2500)
$usageTimer.Add_Tick({ $script:Engine.PollUsageAsync($script:OnUsageSnapshot) })

$cmdTimer = New-Object System.Windows.Threading.DispatcherTimer
$cmdTimer.Interval = [TimeSpan]::FromMilliseconds(700)
$cmdTimer.Add_Tick({
    if (-not (Test-Path $CommandFile)) { return }
    try {
        $raw = Get-Content $CommandFile -Raw -Encoding UTF8
        Remove-Item $CommandFile -Force -ErrorAction SilentlyContinue
        if (-not $raw) { return }
        $cmd = $raw | ConvertFrom-Json
        if ($cmd.action -eq "close" -or $cmd.action -eq "stop") { $script:Window.Close(); return }
        if ($cmd.action -eq "celebrate") { Spawn-Confetti (U "\u00A1Celebraci\u00F3n!") }
        if ($cmd.pet) { Switch-Pet ([string]$cmd.pet).ToLower() $true }
        if ($cmd.accessory) { Switch-Accessory ([string]$cmd.accessory).ToLower() }
        if ($null -ne $cmd.scale -and [double]$cmd.scale -gt 0) { Apply-Scale ([double]$cmd.scale); Play-Sfx "pop" }
        if ($null -ne $cmd.sound) { $script:State.sound = [bool]$cmd.sound; $script:Engine.SoundEnabled = $script:State.sound; Save-State }
        if ($null -ne $cmd.showUsage) { $script:State.showUsage = [bool]$cmd.showUsage; Apply-UsageVisibility; Save-State }
        if ($null -ne $cmd.hideHud) { $script:State.hideHud = [bool]$cmd.hideHud; Apply-UsageVisibility; Save-State }
        if ($null -ne $cmd.walk) { $script:State.walk = [bool]$cmd.walk; $script:Engine.WalkEnabled = $script:State.walk; Save-State }
        if ($null -ne $cmd.physics) { $script:State.physics = [bool]$cmd.physics; $script:Engine.PhysicsEnabled = $script:State.physics; Save-State }
    } catch { }
})

# --- Startup ---
$workArea = [System.Windows.SystemParameters]::WorkArea
if ($script:State.left -ge 0 -and $script:State.left -lt ($workArea.Width - 60) -and
    $script:State.top -ge 0 -and $script:State.top -lt ($workArea.Height - 60)) {
    $script:Window.Left = $script:State.left
    $script:Window.Top  = $script:State.top
} else {
    $script:Window.Left = [Math]::Max(20, $workArea.Right - 220)
    $script:Window.Top  = [Math]::Max(20, $workArea.Bottom - 260)
}

$script:Window.Topmost = $script:State.topmost
Draw-Mascot $script:State.pet
Apply-Scale $script:State.scale
Apply-UsageVisibility

$script:Window.Add_Loaded({
    Init-TrayIcon
    Play-Sfx $script:State.pet
    $script:Engine.Start()
    $script:Engine.PollUsageAsync($script:OnUsageSnapshot)
    $usageTimer.Start()
    $cmdTimer.Start()
})

$script:Window.Add_Closed({
    Close-PetMenu
    if ($script:TrayIcon) {
        try { $script:TrayIcon.Visible = $false; $script:TrayIcon.Dispose() } catch { }
    }
    $script:Engine.Stop()
    $usageTimer.Stop()
    $cmdTimer.Stop()
    Save-State
    Remove-Item $PidFile -Force -ErrorAction SilentlyContinue
    try { $script:Mutex.ReleaseMutex() } catch { }
    try { $script:Mutex.Dispose() } catch { }
})

[void]$script:Window.ShowDialog()
