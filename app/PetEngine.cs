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
    public long GlobalInput;
    public long GlobalOutput;
    public long GlobalCache;
    public int  GlobalTurns;
    public long ActiveChatTokens;
    public string ActiveModel;
    public bool HasQuota;
    public double RemainingFraction;
    public bool HasReset;
    public DateTime ResetUtc;
}

public class TranscriptStats
{
    public string Sig;
    public long Input;
    public long Output;
    public long Cache;
    public int  Turns;
    public string Model;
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
    public UIElement DeltaBadge;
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
    private Dictionary<string, TranscriptStats> _fileCache = new Dictionary<string, TranscriptStats>();
    private DateTime _lastQuotaHttpUtc = DateTime.MinValue;
    private double _cachedRem = -1;
    private DateTime _cachedResetUtc = DateTime.MinValue;
    private bool _pollInFlight = false;
    private static Regex _rxDate  = new Regex("\"created_at\"\\s*:\\s*\"([^\"]+)\"", RegexOptions.Compiled);
    private static Regex _rxIn    = new Regex("\"input_tokens\"\\s*:\\s*(\\d+)", RegexOptions.Compiled);
    private static Regex _rxOut   = new Regex("\"output_tokens\"\\s*:\\s*(\\d+)", RegexOptions.Compiled);
    private static Regex _rxCache = new Regex("\"cache_read_tokens\"\\s*:\\s*(\\d+)", RegexOptions.Compiled);
    private static Regex _rxModel = new Regex("\"model\"\\s*:\\s*\"([^\"]+)\"", RegexOptions.Compiled);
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
        if (DeltaText != null) DeltaText.Text = text;
        if (DeltaBadge != null) DeltaBadge.Opacity = 1.0;
        _deltaTimeLeft = 2.4;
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
            if (DeltaBadge != null)
                DeltaBadge.Opacity = Math.Max(0.0, Math.Min(1.0, _deltaTimeLeft));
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
        long totalIn = 0, totalOut = 0, totalCache = 0;
        int totalTurns = 0;
        DateTime newestWrite = DateTime.MinValue;
        long activeChatTok = 0;
        string activeModel = "";

        if (!string.IsNullOrEmpty(_brainDir) && Directory.Exists(_brainDir))
        {
            foreach (var dir in Directory.GetDirectories(_brainDir))
            {
                string tp = System.IO.Path.Combine(dir, ".system_generated\\logs\\transcript.jsonl");
                if (!File.Exists(tp)) continue;
                var fi = new FileInfo(tp);
                if (fi.LastWriteTimeUtc < windowStart) continue;

                string sig = fi.Length + "|" + fi.LastWriteTimeUtc.Ticks + "|" + windowStart.Ticks;
                TranscriptStats st;
                if (!_fileCache.TryGetValue(tp, out st) || st.Sig != sig)
                {
                    st = ParseTranscript(tp, windowStart, sig);
                    _fileCache[tp] = st;
                }
                totalIn += st.Input;
                totalOut += st.Output;
                totalCache += st.Cache;
                totalTurns += st.Turns;
                if (fi.LastWriteTimeUtc > newestWrite)
                {
                    newestWrite = fi.LastWriteTimeUtc;
                    activeChatTok = st.Input + st.Output;
                    if (!string.IsNullOrEmpty(st.Model)) activeModel = st.Model;
                }
            }
        }
        snap.GlobalInput = totalIn;
        snap.GlobalOutput = totalOut;
        snap.GlobalCache = totalCache;
        snap.GlobalTokens = totalIn + totalOut;
        snap.GlobalTurns = totalTurns;
        snap.ActiveChatTokens = activeChatTok;
        snap.ActiveModel = activeModel;
        return snap;
    }

    private TranscriptStats ParseTranscript(string path, DateTime windowStartUtc, string sig)
    {
        var st = new TranscriptStats { Sig = sig, Model = "" };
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
                    st.Turns++;
                    var mi = _rxIn.Match(line);
                    var mo = _rxOut.Match(line);
                    var mc = _rxCache.Match(line);
                    var mm = _rxModel.Match(line);
                    if (mi.Success) st.Input += long.Parse(mi.Groups[1].Value);
                    if (mo.Success) st.Output += long.Parse(mo.Groups[1].Value);
                    if (mc.Success) st.Cache += long.Parse(mc.Groups[1].Value);
                    if (mm.Success) st.Model = mm.Groups[1].Value;
                }
            }
        }
        catch { }
        return st;
    }
}
