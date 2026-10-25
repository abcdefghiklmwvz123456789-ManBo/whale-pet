# 小鲸鱼余额挂件 —— 独立桌面版 v1.1.2（无边框 / 透明 / 置顶 / 拖拽吸附 / 可调音量 / 音画同步）
# 直接轮询 DeepSeek 余额接口，追踪今日已用；不依赖 DSH Web
# 调试：powershell -File whale-pet.ps1 -SelfTest  → 启动 3 秒后自动演示一次点击效果（30 秒退出）
#       powershell -File whale-pet.ps1 -Diag      → 只做自检（dll 导出 / 资源 / 状态），不弹窗
$ErrorActionPreference = 'Stop'

$selfTest = $args -contains '-SelfTest'
$diagMode = $args -contains '-Diag'

# ---------- 单实例锁：绝不出现两只鱼（不同摆件 id 互不冲突） ----------
$instId  = 'default'
$idArg   = $args | Where-Object { $_ -like '-Instance=*' } | Select-Object -First 1
if ($idArg) { $instId = ($idArg -replace '^-Instance=', '') }
$instId  = ($instId -replace '[^A-Za-z0-9_-]', '')
if (-not $instId) { $instId = 'default' }
$mtxSuffix = if ($instId -eq 'default') { '' } else { '_' + $instId }
$mtxName = if ($selfTest) { 'Global\WhalePetWidget_selftest' } elseif ($diagMode) { 'Global\WhalePetWidget_diag' } else { 'Global\WhalePetWidget' + $mtxSuffix }
$mtx = New-Object System.Threading.Mutex($false, $mtxName)
if (-not $mtx.WaitOne(0)) { exit }

$root      = Split-Path -Parent $MyInvocation.MyCommand.Path
$whalePath = Join-Path $root 'whale.png'
$ruaPath   = Join-Path $root 'rua.gif'
$statePath = if ($instId -eq 'default') { Join-Path $root 'whale-pet-state.json' } else { Join-Path $root "whale-pet-state.$instId.json" }
$errPath   = Join-Path $root 'pet-error.log'
$ledgerPath = Join-Path $root 'pet-ledger.jsonl'
$credPath  = Join-Path $env:USERPROFILE '.dsh\.credentials.yaml'
$keyTxtPath = Join-Path $env:USERPROFILE '.whale-pet\key.txt'
$dshwPath  = Join-Path $env:USERPROFILE '.dsh\.dshw-usage.json'

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

Add-Type -Namespace Pet -Name Dpi -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();'
Add-Type -Namespace Pet -Name Win -MemberDefinition @'
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
[DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr hWnd, IntPtr hAfter, int x, int y, int cx, int cy, uint flags);
[DllImport("user32.dll")] public static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);
[DllImport("user32.dll")] public static extern bool UnregisterHotKey(IntPtr hWnd, int id);
[DllImport("user32.dll")] public static extern bool GetLastInputInfo(ref LASTINPUTINFO plii);
[DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hWnd);
[DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);
[DllImport("winmm.dll", CharSet = CharSet.Auto)] public static extern int mciSendString(string cmd, System.Text.StringBuilder ret, int cch, IntPtr hwnd);
[DllImport("winmm.dll", CharSet = CharSet.Auto)] public static extern bool mciGetErrorString(int err, System.Text.StringBuilder buf, int cch);
[DllImport("winmm.dll")] public static extern int waveOutSetVolume(IntPtr uDeviceID, uint dwVolume);
public struct LASTINPUTINFO { public uint cbSize; public uint dwTime; }
'@
try { [void][Pet.Dpi]::SetProcessDPIAware() } catch { }

function Log-Line([string]$msg) {
  try { [IO.File]::AppendAllText($errPath, ("[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss.fff'), $msg) + "`r`n") } catch { }
}

# ---------- 文案（易语言风格：全部集中在这里，想改直接改） ----------
$script:linesNeutral = @(
  '又来看我啦',
  '余额还行，放心花',
  '你今天花得不多，稳',
  '我记账记得清清楚楚',
  '点我一下就想看余额是吧',
  '这钱我盯着呢，跑不了',
  '要不要看看今天花了多少'
)
$script:linesValley = @(
  '谷价时段，随便跑',
  '半价时间，不跑白不跑'
)
$script:linesPeak = @(
  '高峰时段，省着点用'
)
$script:linesIdle = @(
  '我就趴这儿不动了…',
  '有事点我，没事也行',
  '尾巴尖凉，别的地方热'
)
$script:linesLowBalance = @(
  '余额见底了，去充点吧',
  '钱包在哭，充个值？'
)

# 法定节假日表（北京时间当天全天按谷价计）
# 只写「固定日期」的法定假日；随农历移动的春节/端午/中秋请用下面的 lunar 表按年补
# 春节 2026-02-17~02-23、端午 2026-06-19、中秋 2026-09-25（2026 年放假日，含首尾）
$script:holidays = @(
  '2026-01-01',
  '2026-02-17','2026-02-18','2026-02-19','2026-02-20','2026-02-21','2026-02-22','2026-02-23',
  '2026-04-05','2026-04-06',
  '2026-05-01','2026-05-02','2026-05-03','2026-05-04','2026-05-05',
  '2026-06-19',
  '2026-09-25','2026-09-26','2026-09-27',
  '2026-10-01','2026-10-02','2026-10-03','2026-10-04','2026-10-05','2026-10-06','2026-10-07',
  '2027-01-01',
  '2027-02-05','2027-02-06','2027-02-07','2027-02-08','2027-02-09','2027-02-10','2027-02-11',
  '2027-04-05',
  '2027-05-01','2027-05-02','2027-05-03','2027-05-04','2027-05-05',
  '2027-06-09',
  '2027-09-15',
  '2027-10-01','2027-10-02','2027-10-03','2027-10-04','2027-10-05','2027-10-06','2027-10-07'
)

# ---------- 北京时间 ----------
$script:cnTz = $null
foreach ($tzId in @('China Standard Time', 'Asia/Shanghai')) {
  try { $script:cnTz = [System.TimeZoneInfo]::FindSystemTimeZoneById($tzId); break } catch { }
}
function Get-CnNow {
  if ($script:cnTz) {
    try { return [System.TimeZoneInfo]::ConvertTime([DateTime]::UtcNow, $script:cnTz) } catch { }
  }
  return (Get-Date)
}

function Test-IsPeakTime {
  param($cn)
  try {
    if ($script:holidays -contains $cn.ToString('yyyy-MM-dd')) { return $false }
    if ($cn.DayOfWeek -ge [DayOfWeek]::Monday -and $cn.DayOfWeek -le [DayOfWeek]::Friday) {
      $t = $cn.TimeOfDay
      if (($t -ge [TimeSpan]'09:00:00' -and $t -lt [TimeSpan]'12:00:00') -or ($t -ge [TimeSpan]'14:00:00' -and $t -lt [TimeSpan]'18:00:00')) { return $true }
    }
  } catch { }
  return $false
}

# 下一个峰谷切换点：返回 @{ Peak=<bool>; At=<DateTime 北京时间> }，用于倒计时与准点提醒
function Get-NextTransition {
  param([datetime]$cn)
  try {
    $day = $cn.Date
    for ($d = 0; $d -lt 8; $d++) {
      $cur = $day.AddDays($d)
      if ($script:holidays -contains $cur.ToString('yyyy-MM-dd')) { continue }
      if ($cur.DayOfWeek -eq [DayOfWeek]::Saturday -or $cur.DayOfWeek -eq [DayOfWeek]::Sunday) { continue }
      # 边界 → 切换后的状态（09:00 进入高峰、12:00 回到谷价、14:00 进入高峰、18:00 回到谷价）
      foreach ($span in @(@('09:00', $true), @('12:00', $false), @('14:00', $true), @('18:00', $false))) {
        $t = [TimeSpan]::Parse($span[0])
        $next = $cur + $t
        if ($next -le $cn) { continue }
        $isPeakNow = Test-IsPeakTime $cn
        $isPeakNext = [bool]$span[1]
        if ($isPeakNow -ne $isPeakNext) { return @{ Peak = $isPeakNext; At = $next } }
      }
    }
  } catch { }
  return $null
}

function Format-Span([timespan]$ts) {
  if ($ts.TotalSeconds -lt 0) { $ts = [timespan]::Zero }
  if ($ts.TotalHours -ge 1) { return ('{0}h{1:d2}m' -f [int][math]::Floor($ts.TotalHours), $ts.Minutes) }
  return ('{0}m{1:d2}s' -f $ts.Minutes, $ts.Seconds)
}

# ---------- 状态 ----------
function Load-State {
  $s = [ordered]@{
    x = $null; y = $null; day = ''; dayStart = $null
    lastBalance = $null; todayUsage = 0.0; bubble = $true
    sound = 'duck'; volume = 80; topmost = $true; scale = 1.0
    history = [ordered]@{}; lastTopup = $null; lastSeenBalance = $null
    showCountdown = $true; alertPeak = $true; alertValley = $true
    alertLowBalance = $true; lowBalanceThreshold = 5.0; autoRefreshSec = 60
    legacyMigrated = $false; legacyUsage = 0.0; alertOnSpend = 0.0
  }
  if (Test-Path $statePath) {
    try {
      $o = (Get-Content $statePath -Raw) | ConvertFrom-Json
      foreach ($k in @($s.Keys)) {
        if ($o.PSObject.Properties.Name -contains $k) {
          if ($k -eq 'history') { $h = [ordered]@{}; foreach ($p in $o.history.PSObject.Properties) { $h[$p.Name] = [double]$p.Value }; $s.history = $h }
          else { $s[$k] = $o.$k }
        }
      }
    } catch { Log-Line "state parse failed: $($_.Exception.Message)" }
  }
  if (-not $s.history) { $s.history = [ordered]@{} }
  # 迁移：旧版只把当日数字写在 state 里（旧版连「前一分钟的花费」都会算进来）。
  # 那份旧数字偏差可能很大，搬成「估算」并加标记；准确账从本次起重新累计。
  if ($s.day -and -not $s.history[$s.day] -and [double]$s.todayUsage -gt 0 -and -not $s.legacyMigrated) {
    $s.history[$s.day] = [math]::Round([double]$s.todayUsage, 6)
    $s.legacyUsage = [math]::Round([double]$s.todayUsage, 6)
    $s.legacyMigrated = $true
  }
  if ($null -eq $s.lastSeenBalance -and $null -ne $s.lastBalance) { $s.lastSeenBalance = $s.lastBalance }
  if ($s.day -ne (Get-CnNow).ToString('yyyy-MM-dd') -and (Test-Path $dshwPath)) {
    try {
      $w = (Get-Content $dshwPath -Raw) | ConvertFrom-Json
      if ($w.date -eq (Get-CnNow).ToString('yyyy-MM-dd') -and $null -ne $w.dayStart) {
        $s.day = $w.date; $s.dayStart = [double]$w.dayStart
        $s.todayUsage = [double]$w.todayUsage; $s.lastBalance = [double]$w.lastBalance
      }
    } catch { }
  }
  return $s
}

$script:stateJsonMutex = New-Object System.Threading.Mutex($false)
function Save-State($s) {
  # 原子写 + 互斥：两台（或多实例）同时写不会写坏 json
  try {
    [void]$script:stateJsonMutex.WaitOne(2000)
    $tmp = "$statePath.tmp"
    ($s | ConvertTo-Json -Depth 6) | Set-Content -Path $tmp -Encoding UTF8
    if (Test-Path $statePath) { Remove-Item $statePath -Force -ErrorAction SilentlyContinue }
    Move-Item -Path $tmp -Destination $statePath -Force
  } catch { Log-Line "state save failed: $($_.Exception.Message)" }
  finally { try { $script:stateJsonMutex.ReleaseMutex() } catch { } }
}

function Add-Ledger($kind, [double]$value, [string]$note) {
  try {
    $cn = Get-CnNow
    $rec = [ordered]@{ t = $cn.ToString('yyyy-MM-dd HH:mm:ss'); kind = $kind; value = [math]::Round($value, 4); note = $note }
    [IO.File]::AppendAllText($ledgerPath, ($rec | ConvertTo-Json -Compress) + "`r`n", (New-Object System.Text.UTF8Encoding($false)))
  } catch { Log-Line "ledger failed: $($_.Exception.Message)" }
}

# ---------- API Key：DSH 凭证 → 自有 key.txt ----------
function Get-ApiKey {
  if (Test-Path $credPath) {
    try {
      $m = Select-String -Path $credPath -Pattern 'DEEPSEEK_API_KEY:\s*([^\s#]+)' -ErrorAction SilentlyContinue
      if ($m) { return $m.Matches[0].Groups[1].Value.Trim() }
    } catch { }
  }
  if (Test-Path $keyTxtPath) {
    try { $v = (Get-Content $keyTxtPath -Raw).Trim(); if ($v) { return $v } } catch { }
  }
  return $null
}

# ---------- 界面 ----------
# 窗口布局：气泡（自适应高度）→ 鲸鱼（可缩放）→ 时间/峰谷条 → 今日已用进度条
$script:winW = 200
$script:winH = 292
$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        Topmost="True" ShowInTaskbar="False" ResizeMode="NoResize"
        Width="200" Height="292" Title="小鲸鱼余额挂件">
  <StackPanel Background="Transparent" VerticalAlignment="Top">
    <Border x:Name="Bubble" CornerRadius="11" Background="#E6151A21" Padding="11,8"
            HorizontalAlignment="Right" Margin="0,0,8,2">
      <StackPanel>
        <TextBlock x:Name="BubbleText" Foreground="#FFEDEFF2" FontSize="12"
                   FontFamily="Microsoft YaHei UI" TextAlignment="Right"/>
        <TextBlock x:Name="BubbleSub" Foreground="#FF8FA0B5" FontSize="10.5" Margin="0,2,0,0"
                   FontFamily="Microsoft YaHei UI" TextAlignment="Right" Visibility="Collapsed"/>
        <TextBlock x:Name="SayText" Foreground="#FF7FB2FF" FontSize="11.5" Margin="0,3,0,0"
                   FontFamily="Microsoft YaHei UI" TextAlignment="Right" MaxWidth="172"
                   TextWrapping="Wrap" Visibility="Collapsed"/>
      </StackPanel>
    </Border>
    <Grid x:Name="WhaleGrid" HorizontalAlignment="Right" Margin="0,0,8,0">
      <Image x:Name="Whale" Width="132" Stretch="Uniform" RenderTransformOrigin="0.5,1">
        <Image.RenderTransform>
          <ScaleTransform x:Name="WhaleScale" ScaleX="1" ScaleY="1"/>
        </Image.RenderTransform>
      </Image>
      <Image x:Name="Rua" Width="132" Stretch="Uniform" Opacity="0" Visibility="Collapsed" IsHitTestVisible="False"/>
    </Grid>
    <Border CornerRadius="9" Background="#E011161F" Padding="10,5" HorizontalAlignment="Center" Margin="0,6,0,0">
      <StackPanel Orientation="Horizontal">
        <TextBlock x:Name="ClockText" Foreground="#FFC9D4E0" FontSize="12" FontFamily="Consolas"/>
        <TextBlock x:Name="ClockTag" Foreground="#FF8BE9A8" FontSize="11" FontFamily="Microsoft YaHei UI" Margin="7,1,0,0" VerticalAlignment="Center"/>
        <TextBlock x:Name="CountdownText" Foreground="#FF8FA0B5" FontSize="10" FontFamily="Microsoft YaHei UI" Margin="6,2,0,0" VerticalAlignment="Center"/>
      </StackPanel>
    </Border>
    <Border x:Name="UsageBarWrap" CornerRadius="4" Background="#66101620" Height="5" Width="132" HorizontalAlignment="Center" Margin="0,5,0,0" ToolTip="今日已用 / 今日预算">
      <Border x:Name="UsageBar" CornerRadius="4" Background="#FF7FB2FF" HorizontalAlignment="Left" Width="0"/>
    </Border>
  </StackPanel>
</Window>
'@

$win        = [System.Windows.Markup.XamlReader]::Parse($xaml)
$bubble     = $win.FindName('Bubble')
$bubbleText = $win.FindName('BubbleText')
$bubbleSub  = $win.FindName('BubbleSub')
$sayText    = $win.FindName('SayText')
$whaleGrid  = $win.FindName('WhaleGrid')
$whale      = $win.FindName('Whale')
$rua        = $win.FindName('Rua')
$scale      = $win.FindName('WhaleScale')
$clockText  = $win.FindName('ClockText')
$clockTag   = $win.FindName('ClockTag')
$countText  = $win.FindName('CountdownText')
$usageBar   = $win.FindName('UsageBar')
$usageWrap  = $win.FindName('UsageBarWrap')

$script:brushCache = @{}
function Get-Brush([string]$hex) {
  if (-not $script:brushCache.ContainsKey($hex)) {
    $br = [System.Windows.Media.BrushConverter]::new().ConvertFromString($hex)
    try { $br.Freeze() } catch { }
    $script:brushCache[$hex] = $br
  }
  return $script:brushCache[$hex]
}

function Set-Img($ctrl, $path) {
  if (-not (Test-Path $path)) { return }
  $bi = New-Object System.Windows.Media.Imaging.BitmapImage
  $bi.BeginInit()
  $bi.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
  $bi.UriSource   = New-Object System.Uri($path)
  $bi.EndInit()
  $bi.Freeze()
  $ctrl.Source = $bi
  [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($ctrl, [System.Windows.Media.BitmapScalingMode]::Linear)
}
Set-Img $whale $whalePath

# 鲸鱼缩放动画走位图缓存，Q 弹更顺
try {
  $cache = New-Object System.Windows.Media.BitmapCache
  $cache.RenderAtScale = 1.2
  $whale.CacheMode = $cache
} catch { }

# ---------- 摸头动图：逐帧解码，真正播放 ----------
$script:ruaFrames = New-Object System.Collections.ArrayList
$script:ruaDelays = New-Object System.Collections.ArrayList
$script:ruaIdx    = 0
if (Test-Path $ruaPath) {
  try {
    $dec = New-Object System.Windows.Media.Imaging.GifBitmapDecoder(
      (New-Object System.Uri($ruaPath)),
      [System.Windows.Media.Imaging.BitmapCreateOptions]::PreservePixelFormat,
      [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad)
    for ($i = 0; $i -lt $dec.Frames.Count; $i++) {
      $fr = $dec.Frames[$i]
      $fr.Freeze()
      [void]$script:ruaFrames.Add($fr)
      $d = 80
      foreach ($q in @('/grctlext/Delay', '/gfx/Delay')) {
        try { $v = $fr.Metadata.GetQuery($q); if ($v) { $d = [int]$v * 10; break } } catch { }
      }
      [void]$script:ruaDelays.Add([Math]::Max(40, $d))
    }
  } catch { Log-Line "gif decode failed: $($_.Exception.Message)" }
}

$script:state   = Load-State
$script:key     = Get-ApiKey
$script:dragFrom = $null
$script:lastIdleTitle = $null
$script:trayHinted = $false
$script:refreshFailed = $false
$script:seenRealSpend = $false

# ---------- 应用缩放 ----------
function Apply-Scale {
  $sc = [double]$script:state.scale
  if ($sc -lt 0.6) { $sc = 0.6 }; if ($sc -gt 1.8) { $sc = 1.8 }
  $script:state.scale = $sc
  $imgW = [math]::Round(132 * $sc)
  $whale.Width = $imgW; $rua.Width = $imgW
  $whaleGrid.Height = [double]::NaN
  $usageWrap.Width = [math]::Round(132 * $sc)
  $win.Width  = $script:winW
  $win.Height = 160 + [math]::Round(132 * $sc)
}
Apply-Scale

# 占用探测：另一个进程（另一只鱼）正用着就跳过，避免日志刷屏
if (-not ('Pet.Win' -as [type])) { throw 'Pet.Win 类型未定义' }
function Test-Locked([string]$path) {
  if (-not (Test-Path $path)) { return $false }
  try {
    $fs = [IO.File]::Open($path, 'Open', 'ReadWrite', 'None')
    $fs.Close(); $fs.Dispose()
    return $false
  } catch { return $true }
}

# ---------- 音效：MCI 直播 + 本地副本（按修改时间+大小同步，改过的音效会自动重拷） ----------
$script:sndDir = Join-Path $env:LOCALAPPDATA 'whale-pet-snd'
try { [void][IO.Directory]::CreateDirectory($script:sndDir) } catch { }
foreach ($n in @('Ya1','Ya2','D1','D2')) {
  try {
    foreach ($ext in @('wav','mp3')) {
      $srcF = Join-Path $root "$n.$ext"; $dstF = Join-Path $script:sndDir "$n.$ext"
      if (Test-Path $srcF) {
        $needCopy = $true
        if (Test-Path $dstF) {
          $a = Get-Item $srcF; $b = Get-Item $dstF
          $needCopy = ($a.Length -ne $b.Length) -or ([math]::Abs(($a.LastWriteTimeUtc - $b.LastWriteTimeUtc).TotalSeconds) -gt 1)
        }
        if ($needCopy) {
          if (Test-Locked $dstF) { continue }   # 另一只在用，跳过（下次再同步）
          Copy-Item $srcF $dstF -Force -ErrorAction Stop
          try { (Get-Item $dstF).LastWriteTimeUtc = (Get-Item $srcF).LastWriteTimeUtc } catch { }
        }
      }
    }
  } catch { Log-Line "snd sync failed: $($_.Exception.Message)" }
}
$script:sndOpen = @{}
function Play-Snd([string]$which) {
  if ($script:state.sound -eq 'off') { return }
  $v = [double]$script:state.volume
  if ($v -le 0) { return }
  $prefix = if ($script:state.sound -eq 'fx1') { 'D' } else { 'Ya' }
  $key = $prefix + $which
  $pW = Join-Path $script:sndDir "$key.wav"; $pM = Join-Path $script:sndDir "$key.mp3"
  if (Test-Path $pW) { $p = $pW; $t = 'waveaudio' } elseif (Test-Path $pM) { $p = $pM; $t = 'mpegvideo' } else { Log-Line "mci $key file-missing"; return }
  $alias = "snd_$key"
  if (-not $script:sndOpen.ContainsKey($key)) {
    $e = [Pet.Win]::mciSendString("open `"$p`" type $t alias $alias", $null, 0, [IntPtr]::Zero)
    if ($e -ne 0) { Log-Line "mci open $key type=$t err=$e"; return }
    $script:sndOpen[$key] = $true
  }
  $vol = [int][math]::Round(([math]::Min(1.0, $v / 100.0)) * 1000)
  [void][Pet.Win]::mciSendString("stop $alias", $null, 0, [IntPtr]::Zero)
  [void][Pet.Win]::mciSendString("seek $alias to start", $null, 0, [IntPtr]::Zero)
  if ($t -eq 'waveaudio') {
    $wv = [uint32][math]::Round($vol * 65535.0 / 1000.0)
    [void][Pet.Win]::waveOutSetVolume([IntPtr]::Zero, ($wv -bor ($wv -shl 16)))
    $e2 = 0
  } else {
    $e2 = [Pet.Win]::mciSendString("setaudio $alias volume to $vol", $null, 0, [IntPtr]::Zero)
  }
  $e3 = [Pet.Win]::mciSendString("play $alias", $null, 0, [IntPtr]::Zero)
  if ($e3 -ne 0) { Log-Line "mci play $key type=$t err=$e3 vol-err=$e2" }
}

# ---------- 气泡 ----------
function Update-Bubble {
  $b = $script:state
  if (-not $b.bubble) { $bubble.Visibility = 'Collapsed'; return }
  $bubble.Visibility = 'Visible'
  if (-not $script:key) {
    $bubbleText.Text = "未找到 API Key"
    $bubbleSub.Text  = "右键 → 设置 API Key"
    $bubbleSub.Visibility = 'Visible'
    $bubbleText.Foreground = Get-Brush '#FFEDEFF2'
    return
  }
  if ($null -eq $b.lastBalance) { $bubbleText.Text = "余额 —`n今日 —"; $bubbleSub.Visibility = 'Collapsed'; return }
  $bal = [double]$b.lastBalance
  $bubbleText.Text = ("余额 ¥{0:N2}`n今日 ¥{1:N2}" -f $bal, [double]$b.todayUsage)
  # 副行状态字（四个互斥，优先级：失败 > 低余额 > 估算 > 充值）
  $sub = ''
  if ($script:refreshFailed) { $sub = '刷新失败，重试中…' }
  elseif ($bal -lt [double]$b.lowBalanceThreshold) { $sub = ("余额低于 ¥{0:N0}，记得充值" -f [double]$b.lowBalanceThreshold) }
  elseif ([double]$b.legacyUsage -gt 0 -and -not $script:seenRealSpend) { $sub = ("≈¥{0:N2}（旧版估算）" -f [double]$b.legacyUsage) }
  elseif ($null -ne $b.lastTopup) { $sub = ("最近充值 +¥{0:N2}" -f [double]$b.lastTopup) }
  $bubbleSub.Text = $sub
  $bubbleSub.Visibility = if ($sub) { 'Visible' } else { 'Collapsed' }
  $thr = [double]$b.lowBalanceThreshold
  if ($bal -lt $thr) { $bubbleText.Foreground = [System.Windows.Media.Brushes]::Orange }
  else { $bubbleText.Foreground = Get-Brush '#FFEDEFF2' }
}

function Say-Line {
  param([string[]]$forcePool = $null)
  $cn = Get-CnNow
  $pool = @()
  if ($forcePool -and $forcePool.Count -gt 0) {
    $pool = $forcePool
  } else {
    if (Test-IsPeakTime $cn) { $pool = $script:linesPeak } else { $pool = $script:linesValley }
    $pool = @($pool) + @($script:linesNeutral)
    if ($cn.Hour -lt 5) { $pool += '凌晨了，还折腾呢' }
    if ($null -ne $script:state.lastBalance -and [double]$script:state.lastBalance -lt [double]$script:state.lowBalanceThreshold) {
      $pool += $script:linesLowBalance
    }
  }
  if ($pool.Count -eq 0) { return }
  $sayText.Text = $pool[(Get-Random -Minimum 0 -Maximum $pool.Count)]
  $sayText.Visibility = 'Visible'
  $script:sayTimer.Stop()
  $script:sayTimer.Start()
  Update-WindowSize
}

# 摸头：收起静态鲸鱼，单独播放动图
function Show-Rua {
  if ($script:ruaFrames.Count -eq 0) { return }
  $whale.Visibility = 'Hidden'
  $rua.Visibility   = 'Visible'
  $rua.Opacity      = 1
  $script:ruaIdx = 0
  $rua.Source = $script:ruaFrames[0]
  $script:ruaPlayTimer.Interval = New-Object TimeSpan (0,0,0,0,[int]$script:ruaDelays[0])
  $script:ruaPlayTimer.Start()
  $script:ruaTimer.Stop()
  $script:ruaTimer.Start()
}

function Hide-Rua {
  $script:ruaPlayTimer.Stop()
  $rua.Opacity      = 0
  $rua.Visibility   = 'Collapsed'
  $whale.Visibility = 'Visible'
}

function Bounce {
  try {
    $scale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleXProperty, $null)
    $scale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleYProperty, $null)
    $ease = New-Object System.Windows.Media.Animation.BackEase
    $ease.Amplitude  = 0.6
    $ease.EasingMode = [System.Windows.Media.Animation.EasingMode]::EaseOut
    foreach ($prop in @([System.Windows.Media.ScaleTransform]::ScaleXProperty, [System.Windows.Media.ScaleTransform]::ScaleYProperty)) {
      $kf = New-Object System.Windows.Media.Animation.DoubleAnimationUsingKeyFrames
      $kf.BeginTime = [TimeSpan]::FromMilliseconds(60)
      $k1 = New-Object System.Windows.Media.Animation.LinearDoubleKeyFrame
      $k1.KeyTime = [System.Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromMilliseconds(100))
      $k1.Value   = 1.22
      $k2 = New-Object System.Windows.Media.Animation.EasingDoubleKeyFrame
      $k2.KeyTime = [System.Windows.Media.Animation.KeyTime]::FromTimeSpan([TimeSpan]::FromMilliseconds(540))
      $k2.Value   = 1.0
      $k2.EasingFunction = $ease
      [void]$kf.KeyFrames.Add($k1)
      [void]$kf.KeyFrames.Add($k2)
      [System.Windows.Media.Animation.Timeline]::SetDesiredFrameRate($kf, 120)
      $scale.BeginAnimation($prop, $kf)
    }
  } catch { }
}

$script:ruaPlayTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:ruaPlayTimer.Add_Tick({
  if ($script:ruaFrames.Count -eq 0) { $script:ruaPlayTimer.Stop(); return }
  $rua.Source = $script:ruaFrames[$script:ruaIdx]
  $script:ruaPlayTimer.Interval = New-Object TimeSpan (0,0,0,0,[int]$script:ruaDelays[$script:ruaIdx])
  $script:ruaIdx++
  if ($script:ruaIdx -ge $script:ruaFrames.Count) { $script:ruaIdx = 0 }
})

$script:ruaTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:ruaTimer.Interval = [TimeSpan]::FromMilliseconds(1800)
$script:ruaTimer.Add_Tick({ Hide-Rua; $script:ruaTimer.Stop() })

$script:sayTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:sayTimer.Interval = [TimeSpan]::FromMilliseconds(4200)
$script:sayTimer.Add_Tick({ $sayText.Visibility = 'Collapsed'; $script:sayTimer.Stop(); Update-WindowSize })

# ---------- 时间条：北京时间 + 峰谷时段 + 切换倒计时 ----------
$script:lastPeakState = $null
function Update-Clock {
  try {
    $cn = Get-CnNow
    $clockText.Text = $cn.ToString('HH:mm:ss') + ' 北京'
    $peak = Test-IsPeakTime $cn
    if ($peak) { $clockTag.Text = '高峰'; $clockTag.Foreground = Get-Brush '#FFFFB86C' }
    else { $clockTag.Text = '谷价'; $clockTag.Foreground = Get-Brush '#FF8BE9A8' }
    if ($script:state.showCountdown) {
      $nt = Get-NextTransition $cn
      if ($nt) {
        $left = $nt.At - $cn
        $countText.Text = ('→{0} {1}' -f ($(if ($nt.Peak) { '高峰' } else { '谷价' })), (Format-Span $left))
        $countText.Visibility = 'Visible'
      } else { $countText.Visibility = 'Collapsed' }
    } else { $countText.Visibility = 'Collapsed' }
    # 峰谷切换提醒（只在真正跨过边界那一刻播一次，不重复刷）
    if ($null -ne $script:lastPeakState -and $script:lastPeakState -ne $peak) {
      if ($peak -and $script:state.alertPeak) { Say-Line @($script:linesPeak); Update-TrayTooltip }
      elseif (-not $peak -and $script:state.alertValley) { Say-Line @($script:linesValley); Update-TrayTooltip }
    }
    $script:lastPeakState = $peak
  } catch { Log-Line "clock: $($_.Exception.Message)" }
}
$script:clockTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:clockTimer.Interval = [TimeSpan]::FromSeconds(1)
$script:clockTimer.Add_Tick({ Update-Clock })
Update-Clock
$script:clockTimer.Start()

# ---------- 今日预算条：todayUsage / 最近 7 天日均峰值 ----------
function Update-UsageBar {
  try {
    $today = (Get-CnNow).ToString('yyyy-MM-dd')
    $vals = @()
    foreach ($k in @($script:state.history.Keys)) { if ($k -ne $today) { $vals += [double]$script:state.history[$k] } }
    if ($vals.Count -eq 0) { $usageBar.Width = 0; return }
    $vals = $vals | Sort-Object -Descending | Select-Object -First 7
    $budget = ($vals | Measure-Object -Average).Average
    if ($budget -le 0.01) { $usageBar.Width = 0; return }
    $ratio = [math]::Min(1.0, ([double]$script:state.todayUsage) / $budget)
    $w = [math]::Round(132 * [double]$script:state.scale * $ratio)
    $usageBar.Width = $w
    if ($ratio -ge 1.0) { $usageBar.Background = Get-Brush '#FFE06C6C' }
    elseif ($ratio -ge 0.7) { $usageBar.Background = Get-Brush '#FFFFB86C' }
    else { $usageBar.Background = Get-Brush '#FF7FB2FF' }
    $usageWrap.ToolTip = ("今日 ¥{0:N2} / 近 7 日峰值日均 ¥{1:N2}（{2:P0}）" -f [double]$script:state.todayUsage, $budget, $ratio)
  } catch { }
}

# 窗口高度自适应：气泡/台词可见时给窗口补高度（内容锚定在底部，补出来的空间全在鲸鱼上方）
$script:baseWinH = 292
function Update-WindowSize {
  try {
     = ([System.Windows.SystemParameters]::WorkArea.Top)
    $extra = 0.0
    if ($bubble.Visibility -eq 'Visible') { $extra += $bubble.ActualHeight + 2 }
    if ($sayText.Visibility -eq 'Visible') {
      $hp = $bubble.ActualHeight + 2
      if ($bubble.Visibility -ne 'Visible') { $extra += $hp }
    }
    # 首帧 ActualHeight 还是 0：按行数估算（余额两行 ≈ 46px，台词每行 ≈ 18px）
    if ($bubble.Visibility -eq 'Visible' -and $bubble.ActualHeight -lt 30) {
      $extra = 50.0
      if ($sayText.Visibility -eq 'Visible') { $extra += 20.0 }
    }
    $h = [math]::Round($script:baseWinH + $extra)
    if ([math]::Abs($win.Height - $h) -gt 1) {
      # 底边钉住：高度变化只往上方长，鲸鱼脚不挪位置；顶到屏幕顶部时改为向下长
      $newTop = $win.Top + ($win.Height - $h)
      if ($newTop -lt $cap) { $newTop = $cap }
      $win.Top = $newTop
      $win.Height = $h
    }
  } catch { }
}
function Invoke-ClickEffect {
  Play-Snd '1'
  Show-Rua
  Say-Line
  Bounce
  Refresh-Balance
}

# ---------- 打开 DSH 面板 ----------
function Open-Dsh {
  try {
    $procs = Get-Process -Name 'DeepSeek Harness' -ErrorAction SilentlyContinue
    if ($procs) {
      $p = $procs | Sort-Object StartTime -Descending | Select-Object -First 1
      $h = $p.MainWindowHandle
      if ($h -eq [IntPtr]::Zero) {
        # 主窗口可能是子进程的，按枚举所有该程序窗口找最大的那个
        $best = [IntPtr]::Zero; $bestArea = 0
        foreach ($q in $procs) {
          $hh = $q.MainWindowHandle
          if ($hh -ne [IntPtr]::Zero) {
            $w = $q.MainWindowTitle
            if ($w) { $best = $hh; break }
          }
        }
        $h = $best
      }
      if ($h -ne [IntPtr]::Zero) {
        [void][Pet.Win]::ShowWindow($h, 9)   # SW_RESTORE
        [void][Pet.Win]::SetForegroundWindow($h)
        return
      }
    }
    # 没在跑：拉起桌面客户端
    $exe = Join-Path $env:LOCALAPPDATA 'Programs\DeepSeek Harness\DeepSeek Harness.exe'
    if (Test-Path $exe) { Start-Process -FilePath $exe } else { Say-Line @($script:linesIdle); Say-Text '没找到 DeepSeek Harness' }
  } catch { Log-Line "open dsh: $($_.Exception.Message)" }
}

function Say-Text([string]$msg) {
  $sayText.Text = $msg
  $sayText.Visibility = 'Visible'
  $script:sayTimer.Stop()
  $script:sayTimer.Start()
  Update-WindowSize
}

# ---------- 取余额：后台请求，UI 永不阻塞（网络慢时动画声音也不卡） ----------
$script:bg       = [hashtable]::Synchronized(@{ err = $null; result = $null; currency = $null; available = $null })
$script:bgBusy   = $false
$script:bgPs     = $null
$script:bgHandle = $null
$script:bgRunspace = [runspacefactory]::CreateRunspace()
$script:bgRunspace.Open()
$script:bgLastOk = $null

$script:bgPollTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:bgPollTimer.Interval = [TimeSpan]::FromMilliseconds(400)
$script:bgPollTimer.Add_Tick({
  if (-not $script:bgBusy) { return }
  try {
    if ($script:bgPs.InvocationStateInfo.State -ne 'Completed') {
      if ($script:bgPs.InvocationStateInfo.State -eq 'Failed') {
        try { $script:bgPs.EndInvoke($script:bgHandle) } catch { Log-Line "balance job failed: $($_.Exception.Message)" }
        $script:bgBusy = $false
        $bubbleSub.Text = '请求异常，稍后重试'; $bubbleSub.Visibility = 'Visible'
      }
      return
    }
    try { $script:bgPs.EndInvoke($script:bgHandle) } catch { Log-Line "balance EndInvoke: $($_.Exception.Message)" }
    $script:bgBusy = $false
    $bal = $null
    if (-not [string]::IsNullOrEmpty([string]$script:bg.result)) { $bal = [double]$script:bg.result }
    if ($null -ne $bal) { Apply-Balance $bal } else { Show-BalanceError }
  } catch { }
})

function Show-BalanceError {
  $msg = [string]$script:bg.err
  if (-not $msg) { $msg = '未知错误' }
  if ($msg.Length -gt 40) { $msg = $msg.Substring(0, 40) + '…' }
  Log-Line "balance error: $msg"
  $script:refreshFailed = $true
  $bubbleSub.Text = "刷新失败：$msg"
  $bubbleSub.Visibility = 'Visible'
  if ($bubble.Visibility -ne 'Visible') { $bubble.Visibility = 'Visible' }
}

# 记账核心：只把「首次观测」和「余额下降」算进当日消耗，跨日自动归零
function Apply-Balance([double]$bal) {
  $today = (Get-CnNow).ToString('yyyy-MM-dd')
  $b = $script:state
  $delta = 0.0
  if ($b.day -ne $today) {
    # 跨日：把昨天记进历史，今天重新起算
    if ($b.day -and $null -ne $b.lastBalance) { $b.history[$b.day] = [math]::Round([double]$b.todayUsage, 6) }
    $b.day = $today
    $b.dayStart = $bal
    $b.todayUsage = 0.0
    $b.lastSeenBalance = $bal
  } else {
    if ($null -eq $b.dayStart) { $b.dayStart = $bal; $b.lastSeenBalance = $bal }
    $prev = $b.lastSeenBalance
    if ($null -ne $prev) {
      $diff = [double]$prev - $bal
      if ($diff -gt 0.000001) { $delta = $diff }
    }
    $b.lastSeenBalance = $bal
  }
  if ($delta -gt 0) {
    $b.todayUsage = [math]::Round([double]$b.todayUsage + $delta, 6)
    $script:seenRealSpend = $true
    $b.history[$today] = [math]::Round([double]$b.todayUsage, 6)
  }
  # 充值：单次上涨超过 ¥1 才认（避免接口抖动刷屏）
  if ($null -ne $b.lastBalance) {
    $rise = $bal - [double]$b.lastBalance
    if ($rise -gt 1.0) {
      $b.lastTopup = [math]::Round($rise, 4)
      Add-Ledger 'topup' $rise 'balance-rose'
    }
  }
  if ($delta -gt 0) { Add-Ledger 'spend' $delta '' }
  $b.lastBalance = $bal
  $script:bgLastOk = Get-Date
  $script:refreshFailed = $false
  Save-State $b
  Update-Bubble
  Update-UsageBar
  Update-TrayTooltip
  # 余额过低提醒（每天只提醒一次）
  if ($bal -lt [double]$b.lowBalanceThreshold -and $b.alertLowBalance) {
    $flagKey = "lowAlert_$today"
    if (-not $b[$flagKey]) {
      $b[$flagKey] = $true
      Say-Line @($script:linesLowBalance)
      Play-Snd '2'
    }
  }
}

function Start-BalanceJob {
  if ($script:bgBusy) { return }
  if (-not $script:key) { $script:key = Get-ApiKey }
  if (-not $script:key) { Update-Bubble; return }
  $script:bg.err = $null; $script:bg.result = $null; $script:bg.currency = $null; $script:bg.available = $null
  try { if ($script:bgPs) { $script:bgPs.Dispose() } } catch { }
  $script:bgPs = [powershell]::Create()
  $script:bgPs.Runspace = $script:bgRunspace
  [void]$script:bgPs.AddScript({
    param($box, $apiKey)
    try {
      $r = Invoke-RestMethod -Uri 'https://api.deepseek.com/user/balance' -Headers @{ Authorization = ("Bearer " + $apiKey) } -TimeoutSec 20
      $info = $r.balance_infos | Select-Object -First 1
      $box.result   = [string]$info.total_balance
      $box.currency = [string]$info.currency
      $box.available = [string]$r.is_available
    } catch { $box.err = $_.Exception.Message }
  })
  [void]$script:bgPs.AddArgument($script:bg)
  [void]$script:bgPs.AddArgument($script:key)
  $script:bgHandle = $script:bgPs.BeginInvoke()
  $script:bgBusy = $true
  $script:bgPollTimer.Start()
}

function Refresh-Balance {
  if ($null -ne $script:dragFrom) { return }
  Start-BalanceJob
}

# ---------- 初始位置（越界自动回右下角；多显示器按鼠标所在屏幕） ----------
function Get-TargetArea {
  try {
    $cur = [System.Windows.Forms.Screen]::FromPoint([System.Windows.Forms.Cursor]::Position)
    $d = $cur.WorkingArea
    return New-Object System.Windows.Rect($d.Left, $d.Top, $d.Width, $d.Height)
  } catch {
    return [System.Windows.SystemParameters]::WorkArea
  }
}
$wa = Get-TargetArea
$win.WindowStartupLocation = 'Manual'
$sx = $script:state.x; $sy = $script:state.y
$okPos = ($null -ne $sx -and $null -ne $sy -and
          (([double]$sx) + 60) -gt ($wa.Left) -and ([double]$sx) -lt ($wa.Right - 20) -and
          (([double]$sy) + 60) -gt ($wa.Top)  -and ([double]$sy) -lt ($wa.Bottom - 20))
if ($okPos) {
  $win.Left = [double]$sx
  $win.Top  = [double]$sy
} else {
  $win.Left = $wa.Right - $script:winW
  $win.Top  = $wa.Bottom - $script:winH
  $script:state.x = $win.Left; $script:state.y = $win.Top
}
if (-not $script:state.bubble) { $bubble.Visibility = 'Hidden' }
$win.Topmost = [bool]$script:state.topmost

# ---------- 开机自启 ----------
$script:runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$script:runName = if ($instId -eq 'default') { 'WhalePet' } else { "WhalePet_$instId" }
# 开机自启：写一个 VBS 到「启动」文件夹，由 wscript 以 0 号窗口（完全不闪黑框）拉起 PowerShell。
# 不用 HKCU\...\Run 直接调 powershell.exe 的原因：那样每次开机都会闪一下控制台窗口。
$script:startupDir = [Environment]::GetFolderPath('Startup')
$script:vbsPath = Join-Path $script:startupDir ("whale-pet-autostart{0}.vbs" -f $(if ($instId -eq 'default') { '' } else { "-$instId" }))
function Get-AutostartTarget {
  $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
  $cmd = '"{0}" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "{1}"' -f $ps, $scriptPath
  if ($instId -ne 'default') { $cmd += " -Instance=$instId" }
  return $cmd
}
function Get-AutostartVbs {
  $cmd = Get-AutostartTarget
  # VBScript 字符串里 " 要写成 ""；0 = 隐藏窗口，False = 不等待
  $escaped = $cmd.Replace('"', '""')
  return 'CreateObject("WScript.Shell").Run "' + $escaped + '", 0, False' + "`r`n"
}
function Test-Autostart {
  try {
    if (-not (Test-Path $script:vbsPath)) { return $false }
    # 目标被改过（脚本挪了位置）也算没配好，交给 Set-Autostart 重写
    $want = (Get-AutostartVbs).TrimEnd([char]13, [char]10)
    $have = [IO.File]::ReadAllText($script:vbsPath, [System.Text.Encoding]::Unicode)
    return ($have.TrimEnd([char]13,[char]10) -eq $want)
  } catch { return $false }
}
function Set-Autostart([bool]$on) {
  try {
    if ($on) {
      if (-not (Test-Path $script:startupDir)) { [void][IO.Directory]::CreateDirectory($script:startupDir) }
      [IO.File]::WriteAllText($script:vbsPath, (Get-AutostartVbs), (New-Object System.Text.UnicodeEncoding($false, $false)))
      # 顺手清掉 v1.1.2 早期版本可能写进 Run 键的条目，避免开机启动两只
      Remove-ItemProperty -Path $script:runKey -Name $script:runName -ErrorAction SilentlyContinue
      Remove-ItemProperty -Path $script:runKey -Name 'WhalePet' -ErrorAction SilentlyContinue
      Log-Line "autostart on -> $script:vbsPath"
    } else {
      Remove-Item $script:vbsPath -Force -ErrorAction SilentlyContinue
      Remove-ItemProperty -Path $script:runKey -Name $script:runName -ErrorAction SilentlyContinue
      Remove-ItemProperty -Path $script:runKey -Name 'WhalePet' -ErrorAction SilentlyContinue
      Log-Line 'autostart off'
    }
    return (Test-Autostart)
  } catch { Log-Line "autostart: $($_.Exception.Message)"; return $false }
}
$scriptPath = $MyInvocation.MyCommand.Path

# ---------- 托盘图标 ----------
$script:tray = $null
$script:trayMenu = $null
try {
  $script:tray = New-Object System.Windows.Forms.NotifyIcon
  if (Test-Path $whalePath) {
    $bmp = [System.Drawing.Bitmap]::FromFile($whalePath)
    $icon = [System.Drawing.Icon]::FromHandle($bmp.GetHicon())
    $script:tray.Icon = $icon
  } else {
    $script:tray.Icon = [System.Drawing.SystemIcons]::Application
  }
  $script:tray.Text = '小鲸鱼余额挂件'
  $script:tray.Visible = $true
  $script:tray.ShowBalloonTip(6000, '小鲸鱼已就位', '左键显示/隐藏 · 右键看菜单 · 双击鲸鱼打开 DSH', [System.Windows.Forms.ToolTipIcon]::None)
  $script:tray.Add_MouseClick({
    param($s, $e)
    if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) { Toggle-PetWindow }
  })
} catch { Log-Line "tray init failed: $($_.Exception.Message)" }

function Update-TrayTooltip {
  if (-not $script:tray) { return }
  try {
    $cn = Get-CnNow
    $peak = if (Test-IsPeakTime $cn) { '高峰' } else { '谷价' }
    $bal = if ($null -ne $script:state.lastBalance) { ('¥{0:N2}' -f [double]$script:state.lastBalance) } else { '—' }
    $use = if ($null -ne $script:state.todayUsage) { ('¥{0:N2}' -f [double]$script:state.todayUsage) } else { '—' }
    $t = "小鲸鱼 · 余额 $bal · 今日 $use · $peak {0}" -f $cn.ToString('HH:mm')
    if ($t.Length -gt 63) { $t = $t.Substring(0, 63) }
    $script:tray.Text = $t
  } catch { }
}

function Toggle-PetWindow {
  if ($win.IsVisible) { $win.Hide() }
  else { $win.Show(); if ($script:state.topmost) { $win.Topmost = $true } }
}

function Show-Center {
  $win.Show()
  [void][Pet.Win]::ShowWindow($h, 4)
  [void][Pet.Win]::SetForegroundWindow($h)
}

# 托盘右键菜单（与窗口右键菜单同一批动作，重建前先清空，避免菜单复用陷阱）
function Build-TrayMenu {
  if (-not $script:tray) { return }
  $m = New-Object System.Windows.Forms.ContextMenuStrip
  $add = {
    param($items, $text, $action, $checked = $null)
    $it = New-Object System.Windows.Forms.ToolStripMenuItem($text)
    if ($null -ne $checked) { $it.Checked = [bool]$checked }
    $it.add_Click($action)
    [void]$items.Items.Add($it)
    return $it
  }
  [void](& $add $m '显示 / 隐藏' { Toggle-PetWindow })
  [void](& $add $m '立即刷新' { Refresh-Balance })
  [void](& $add $m '打开 DSH' { Open-Dsh })
  $vol = New-Object System.Windows.Forms.ToolStripMenuItem('音量')
  foreach ($lv in @(100, 80, 60, 40, 20)) {
    $item = New-Object System.Windows.Forms.ToolStripMenuItem("$lv%")
    $item.Checked = ([int]$script:state.volume -eq $lv)
    $lvCopy = $lv
    $item.add_Click({ $script:state.volume = [int]$lvCopy; Save-State $script:state; Play-Snd '2'; Build-TrayMenu }.GetNewClosure())
    [void]$vol.DropDownItems.Add($item)
  }
  [void]$m.Items.Add($vol)
  $snd = New-Object System.Windows.Forms.ToolStripMenuItem('音效')
  foreach ($mode in @('duck', 'fx1', 'off')) {
    $label = switch ($mode) { 'duck' { '小黄鸭' } 'fx1' { '音效1' } 'off' { '静音' } }
    $it = New-Object System.Windows.Forms.ToolStripMenuItem($label)
    $it.Checked = ($script:state.sound -eq $mode)
    $modeCopy = $mode
    $it.add_Click({
      $script:state.sound = $modeCopy; Save-State $script:state
      if ($modeCopy -ne 'off') { Play-Snd '2' }
      Build-TrayMenu; Sync-CheckMarks
    }.GetNewClosure())
    [void]$snd.DropDownItems.Add($it)
  }
  [void]$m.Items.Add($snd)
  [void]$m.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
  $auto = $null
  try {
    $isAuto = Test-Autostart
    $it = New-Object System.Windows.Forms.ToolStripMenuItem('开机自启')
    $it.Checked = $isAuto
    $it.add_Click({ $on = -not (Test-Autostart); Set-Autostart $on; Build-TrayMenu }.GetNewClosure())
    [void]$m.Items.Add($it)
  } catch { }
  [void](& $add $m '回到右下角' { Reset-Position })
  [void](& $add $m '用量统计…' { Show-Stats })
  [void](& $add $m '导出消耗记录…' { Export-Ledger })
  [void](& $add $m '设置 API Key…' { Prompt-ApiKey })
  [void]$m.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))
  [void](& $add $m '退出挂件' { $win.Close() })
  $script:tray.ContextMenuStrip = $m
  $script:trayMenu = $m
}

# ---------- 统计面板（今日 / 昨天 / 近 7 天 / 近 30 天 / 最近充值） ----------
function Show-Stats {
  try {
    $b = $script:state
    $today = (Get-CnNow).ToString('yyyy-MM-dd')
    $yday = (Get-CnNow).AddDays(-1).ToString('yyyy-MM-dd')
    $sum = { param($keys) ($keys | ForEach-Object { [double]($b.history[$_]) } | Measure-Object -Sum).Sum }
    $last7 = 0..6 | ForEach-Object { (Get-CnNow).AddDays(-$_).ToString('yyyy-MM-dd') }
    $last30 = 0..29 | ForEach-Object { (Get-CnNow).AddDays(-$_).ToString('yyyy-MM-dd') }
    $bal = if ($null -ne $b.lastBalance) { '¥{0:N2}' -f [double]$b.lastBalance } else { '—' }
    $bar = ''
    foreach ($d in ($last7 | Select-Object -Reverse)) {
      $v = [double]($b.history[$d])
      $n = if ($v -le 0) { 0 } elseif ($v -lt 0.5) { 1 } elseif ($v -lt 1) { 2 } elseif ($v -lt 3) { 3 } elseif ($v -lt 6) { 4 } else { 5 }
      $bar += @('·', '▁', '▂', '▄', '▆', '█')[$n]
    }
    $msg = @"
余额        $bal
今日已用    ¥$([math]::Round([double]$b.todayUsage,2))
昨日        ¥$([math]::Round([double]($b.history[$yday]),2))
近 7 天     ¥$([math]::Round((& $sum $last7),2))
近 30 天    ¥$([math]::Round((& $sum $last30),2))
最近充值    $(if ($null -ne $b.lastTopup) { '¥' + [math]::Round([double]$b.lastTopup,2) } else { '—' })

近 7 天柱状  $bar
"@
    [System.Windows.MessageBox]::Show($msg, '小鲸鱼 · 用量统计', 'OK', 'Information') | Out-Null
  } catch { Log-Line "stats: $($_.Exception.Message)" }
}
function Reset-Position {
  $area = Get-TargetArea
  $win.Left = $area.Right - $script:winW
  $win.Top  = $area.Bottom - $script:winH
  $script:state.x = $win.Left; $script:state.y = $win.Top
  Save-State $script:state
}

function Export-Ledger {
  try {
    if (-not (Test-Path $ledgerPath)) { Say-Text '还没有消耗记录'; return }
    $dlg = New-Object System.Windows.Forms.SaveFileDialog
    $dlg.FileName = "whale-pet-ledger-{0}.jsonl" -f (Get-CnNow).ToString('yyyyMMdd')
    $dlg.Filter = 'JSON Lines (*.jsonl)|*.jsonl|CSV (*.csv)|*.csv'
    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
      if ($dlg.FileName -like '*.csv') {
        $rows = Get-Content $ledgerPath | ForEach-Object { $_ | ConvertFrom-Json }
        $rows | Select-Object t, kind, value, note | Export-Csv -Path $dlg.FileName -NoTypeInformation -Encoding UTF8
      } else {
        Copy-Item $ledgerPath $dlg.FileName -Force
      }
      Say-Text '消耗记录已导出'
    }
  } catch { Log-Line "export: $($_.Exception.Message)"; Say-Text '导出失败' }
}

function Prompt-ApiKey {
  try {
    $dlg = New-Object System.Windows.Forms.Form
    $dlg.Text = '设置 DeepSeek API Key'
    $dlg.Size = New-Object System.Drawing.Size(430, 170)
    $dlg.StartPosition = 'CenterScreen'
    $dlg.FormBorderStyle = 'FixedDialog'
    $dlg.MaximizeBox = $false; $dlg.MinimizeBox = $false; $dlg.TopMost = $true
    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = 'sk-...（platform.deepseek.com 获取，只存本机 ~/.whale-pet/key.txt）'
    $lbl.AutoSize = $false
    $lbl.SetBounds(12, 10, 400, 20)
    $txt = New-Object System.Windows.Forms.TextBox
    $txt.SetBounds(12, 34, 394, 24)
    $txt.UseSystemPasswordChar = $true
    if ($script:key) { $txt.Text = $script:key }
    $show = New-Object System.Windows.Forms.CheckBox
    $show.Text = '显示'
    $show.SetBounds(12, 64, 60, 22)
    $show.Add_CheckedChanged({ $txt.UseSystemPasswordChar = -not $show.Checked }.GetNewClosure())
    $ok = New-Object System.Windows.Forms.Button
    $ok.Text = '保存'
    $ok.SetBounds(240, 92, 80, 26)
    $ok.Add_Click({ $dlg.DialogResult = 'OK' }.GetNewClosure())
    $cancel = New-Object System.Windows.Forms.Button
    $cancel.Text = '取消'
    $cancel.SetBounds(326, 92, 80, 26)
    $cancel.Add_Click({ $dlg.DialogResult = 'Cancel' }.GetNewClosure())
    $dlg.Controls.AddRange(@($lbl, $txt, $show, $ok, $cancel))
    $dlg.AcceptButton = $ok; $dlg.CancelButton = $cancel
    if ($dlg.ShowDialog() -eq 'OK') {
      $v = $txt.Text.Trim()
      if ($v) {
        $dir = Split-Path -Parent $keyTxtPath
        if (-not (Test-Path $dir)) { [void][IO.Directory]::CreateDirectory($dir) }
        Set-Content -Path $keyTxtPath -Value $v -Encoding UTF8 -NoNewline
        $script:key = $v
        Update-Bubble
        Refresh-Balance
      }
    }
  } catch { Log-Line "prompt key: $($_.Exception.Message)" }
  finally { try { $dlg.Dispose() } catch { } }
}

# ---------- 窗口右键菜单 ----------
$menu      = New-Object System.Windows.Controls.ContextMenu
$miRefresh = New-Object System.Windows.Controls.MenuItem; $miRefresh.Header = '立即刷新'
$miOpen    = New-Object System.Windows.Controls.MenuItem; $miOpen.Header    = '打开 DSH'
$miBubble  = New-Object System.Windows.Controls.MenuItem; $miBubble.Header  = '隐藏气泡'
$miCount   = New-Object System.Windows.Controls.MenuItem; $miCount.Header   = '显示峰谷倒计时'; $miCount.IsCheckable = $true
$miVol     = New-Object System.Windows.Controls.MenuItem; $miVol.Header     = '音量'
$miSize    = New-Object System.Windows.Controls.MenuItem; $miSize.Header    = '大小'
$miDuck    = New-Object System.Windows.Controls.MenuItem; $miDuck.Header    = '音效：小黄鸭'; $miDuck.IsCheckable = $true
$miFx1     = New-Object System.Windows.Controls.MenuItem; $miFx1.Header     = '音效：音效1';  $miFx1.IsCheckable = $true
$miMute    = New-Object System.Windows.Controls.MenuItem; $miMute.Header    = '静音';         $miMute.IsCheckable = $true
$miAuto    = New-Object System.Windows.Controls.MenuItem; $miAuto.Header    = '开机自启';     $miAuto.IsCheckable = $true
$miTop     = New-Object System.Windows.Controls.MenuItem; $miTop.Header     = '取消置顶'
$miReset   = New-Object System.Windows.Controls.MenuItem; $miReset.Header   = '回到右下角'
$miStats   = New-Object System.Windows.Controls.MenuItem; $miStats.Header   = '用量统计…'
$miExport  = New-Object System.Windows.Controls.MenuItem; $miExport.Header  = '导出消耗记录…'
$miKey     = New-Object System.Windows.Controls.MenuItem; $miKey.Header     = '设置 API Key…'
$miExit    = New-Object System.Windows.Controls.MenuItem; $miExit.Header    = '退出挂件'

function Sync-CheckMarks {
  $miDuck.IsChecked  = ($script:state.sound -eq 'duck')
  $miFx1.IsChecked   = ($script:state.sound -eq 'fx1')
  $miMute.IsChecked  = ($script:state.sound -eq 'off')
  $miCount.IsChecked = [bool]$script:state.showCountdown
  $miAuto.IsChecked  = (Test-Autostart)
  $miBubble.Header   = if ($script:state.bubble) { '隐藏气泡' } else { '显示气泡' }
  $miTop.Header      = if ($script:state.topmost) { '取消置顶' } else { '设为置顶' }
}
Sync-CheckMarks

$script:volItems = @{}
foreach ($lv in @(100, 80, 60, 40, 20)) {
  $mi = New-Object System.Windows.Controls.MenuItem
  $mi.Header      = "$lv%"
  $mi.IsCheckable = $true
  $mi.Tag         = $lv
  $mi.Add_Click({
    $script:state.volume = [int]$this.Tag
    foreach ($k in $script:volItems.Keys) { $script:volItems[$k].IsChecked = ([int]$k -eq [int]$script:state.volume) }
    Save-State $script:state
    Play-Snd '2'
  })
  $miVol.Items.Add($mi) | Out-Null
  $script:volItems[$lv] = $mi
}
$curVol = [int]$script:state.volume
if (-not $script:volItems.ContainsKey($curVol)) { $curVol = 80; $script:state.volume = 80 }
$script:volItems[$curVol].IsChecked = $true

foreach ($sz in @(0.75, 1.0, 1.25, 1.5)) {
  $mi = New-Object System.Windows.Controls.MenuItem
  $mi.Header      = ('{0:P0}' -f $sz)
  $mi.IsCheckable = $true
  $mi.Tag         = $sz
  $mi.IsChecked   = ([math]::Abs([double]$script:state.scale - $sz) -lt 0.01)
  $mi.Add_Click({
    $script:state.scale = [double]$this.Tag
    Apply-Scale
    foreach ($c in $miSize.Items) { $c.IsChecked = ([math]::Abs([double]$c.Tag - [double]$script:state.scale) -lt 0.01) }
    Save-State $script:state
    Update-UsageBar
  })
  $miSize.Items.Add($mi) | Out-Null
}

$miRefresh.Add_Click({ Refresh-Balance })
$miOpen.Add_Click({ Open-Dsh })
$miBubble.Add_Click({
  $script:state.bubble = -not [bool]$script:state.bubble
  Update-Bubble
  Update-WindowSize
  Save-State $script:state
  Sync-CheckMarks
})
$miCount.Add_Click({
  $script:state.showCountdown = -not [bool]$script:state.showCountdown
  Update-Clock
  Save-State $script:state
})
$miDuck.Add_Click({ $script:state.sound = 'duck'; Save-State $script:state; Sync-CheckMarks; Build-TrayMenu; Play-Snd '2' })
$miFx1.Add_Click({  $script:state.sound = 'fx1';  Save-State $script:state; Sync-CheckMarks; Build-TrayMenu; Play-Snd '2' })
$miMute.Add_Click({ $script:state.sound = 'off';  Save-State $script:state; Sync-CheckMarks; Build-TrayMenu })
$miAuto.Add_Click({
  Set-Autostart (-not (Test-Autostart))
  Sync-CheckMarks
  Build-TrayMenu
})
$miTop.Add_Click({
  $script:state.topmost = -not [bool]$script:state.topmost
  $win.Topmost = [bool]$script:state.topmost
  Save-State $script:state
  Sync-CheckMarks
})
$miReset.Add_Click({ Reset-Position })
$miStats.Add_Click({ Show-Stats })
$miExport.Add_Click({ Export-Ledger })
$miKey.Add_Click({ Prompt-ApiKey })
$miExit.Add_Click({ $win.Close() })
$menu.Add_Opened({ Sync-CheckMarks })

$menu.Items.Add($miRefresh) | Out-Null
$menu.Items.Add($miOpen)    | Out-Null
$menu.Items.Add($miBubble)  | Out-Null
$menu.Items.Add($miCount)   | Out-Null
$menu.Items.Add($miVol)     | Out-Null
$menu.Items.Add($miSize)    | Out-Null
$menu.Items.Add((New-Object System.Windows.Controls.Separator)) | Out-Null
$menu.Items.Add($miDuck)    | Out-Null
$menu.Items.Add($miFx1)     | Out-Null
$menu.Items.Add($miMute)    | Out-Null
$menu.Items.Add((New-Object System.Windows.Controls.Separator)) | Out-Null
$menu.Items.Add($miAuto)    | Out-Null
$menu.Items.Add($miTop)     | Out-Null
$menu.Items.Add($miReset)   | Out-Null
$menu.Items.Add((New-Object System.Windows.Controls.Separator)) | Out-Null
$menu.Items.Add($miStats)   | Out-Null
$menu.Items.Add($miExport)  | Out-Null
$menu.Items.Add($miKey)     | Out-Null
$menu.Items.Add((New-Object System.Windows.Controls.Separator)) | Out-Null
$menu.Items.Add($miExit)    | Out-Null
$win.ContextMenu = $menu

# ---------- 按压 / 点击 / 拖拽 / 滚轮缩放 ----------
$script:dragWin   = $null
$script:dragMoved = $false
$script:dpiScale  = 1.0
$script:clickTimer = $null

$press = {
  try { [void]$win.CaptureMouse() } catch { }
  $script:dragMoved = $false
  $script:dragFrom  = [System.Windows.Forms.Cursor]::Position
  $script:dragWin   = @{ L = $win.Left; T = $win.Top }
  $scale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleXProperty, $null)
  $scale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleYProperty, $null)
  $scale.ScaleX = 0.93
  $scale.ScaleY = 0.93
}

$move = {
  if ($null -eq $script:dragFrom) { return }
  $cur = [System.Windows.Forms.Cursor]::Position
  $dx = ($cur.X - $script:dragFrom.X) / $script:dpiScale
  $dy = ($cur.Y - $script:dragFrom.Y) / $script:dpiScale
  if (-not $script:dragMoved -and ([math]::Abs($dx) -gt 3 -or [math]::Abs($dy) -gt 3)) { $script:dragMoved = $true }
  if ($script:dragMoved) {
    $win.Left = $script:dragWin.L + $dx
    $win.Top  = $script:dragWin.T + $dy
  }
}

$release = {
  if ($null -eq $script:dragFrom) { return }
  $script:dragFrom = $null
  try { $win.ReleaseMouseCapture() } catch { }
  $scale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleXProperty, $null)
  $scale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleYProperty, $null)
  $scale.ScaleX = 1.0
  $scale.ScaleY = 1.0
  if ($script:dragMoved) {
    $area = Get-TargetArea
    if ([math]::Abs($win.Left - $area.Left)  -lt 50) { $win.Left = $area.Left }
    if ([math]::Abs($win.Left + $win.ActualWidth - $area.Right) -lt 50) { $win.Left = $area.Right - $win.ActualWidth }
    if ([math]::Abs($win.Top  - $area.Top)   -lt 50) { $win.Top  = $area.Top }
    if ([math]::Abs($win.Top + $win.ActualHeight - $area.Bottom) -lt 50) { $win.Top = $area.Bottom - $win.ActualHeight }
    $script:state.x = $win.Left; $script:state.y = $win.Top
    Save-State $script:state
  } else {
    # 单击 vs 双击：300ms 内不复位，双击直接开 DSH
    if ($null -ne $script:clickTimer -and $script:clickTimer.IsEnabled) {
      $script:clickTimer.Stop()
      Invoke-ClickEffect
      Open-Dsh
      return
    }
    $script:clickTimer = New-Object System.Windows.Threading.DispatcherTimer
    $script:clickTimer.Interval = [TimeSpan]::FromMilliseconds(300)
    $script:clickTimer.Add_Tick({ $script:clickTimer.Stop(); Invoke-ClickEffect })
    $script:clickTimer.Start()
  }
}
$win.Add_MouseLeftButtonDown($press)
$win.Add_MouseMove($move)
$win.Add_MouseLeftButtonUp($release)
# 兜底：鼠标捕获丢失时清掉拖拽态，防止卡在"半按"状态
$win.Add_LostMouseCapture({
  if ($null -ne $script:dragFrom -and -not $script:dragMoved) { $script:dragFrom = $null }
})

# 滚轮缩放（按住 Ctrl 才缩放，避免滚动页面时误触；直接滚也支持，方便鼠标党）
$win.Add_MouseWheel({
  param($s, $e)
  $step = if ($e.Delta -gt 0) { 0.1 } else { -0.1 }
  $script:state.scale = [math]::Round([double]$script:state.scale + $step, 2)
  Apply-Scale
  Update-UsageBar
})

# ---------- 休息提醒：连续使用满 N 分钟（默认 60）说一句，只在真正在动键盘鼠标时计时 ----------
$script:restMinutes = 60
$script:lastRestTip = Get-Date
$script:restTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:restTimer.Interval = [TimeSpan]::FromMinutes(1)
$script:restTimer.Add_Tick({
  try {
    $li = New-Object Pet.Win+LASTINPUTINFO
    $li.cbSize = [System.Runtime.InteropServices.Marshal]::SizeOf($li)
    if (-not [Pet.Win]::GetLastInputInfo([ref]$li)) { return }
    $idleMin = ([Environment]::TickCount - [int]$li.dwTime) / 60000.0
    # 已经离开 5 分钟以上 = 正在休息，下次重新计时
    if ($idleMin -ge 5) { $script:lastRestTip = Get-Date; return }
    if (((Get-Date) - $script:lastRestTip).TotalMinutes -ge $script:restMinutes) {
      $script:lastRestTip = Get-Date
      $tips = @('坐了一个钟头了，起来走走', '喝口水吧，眼睛也该歇会儿', '腰要不要先挺直一下')
      $sayText.Text = $tips[(Get-Random -Minimum 0 -Maximum $tips.Count)]
      $sayText.Visibility = 'Visible'
      $script:sayTimer.Stop(); $script:sayTimer.Start()
      Update-WindowSize
      Play-Snd '2'
    }
  } catch { }
})
$script:restTimer.Start()
# ---------- 停顿感知：5 分钟无输入自动说一句（只在你没在忙时） ----------
$script:idleTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:idleTimer.Interval = [TimeSpan]::FromSeconds(5)
$script:idleTimer.Add_Tick({
  try {
    if ($sayText.Visibility -eq 'Visible') { return }
    if ($null -ne $script:dragFrom) { return }
    $li = New-Object Pet.Win+LASTINPUTINFO
    $li.cbSize = [System.Runtime.InteropServices.Marshal]::SizeOf($li)
    if (-not [Pet.Win]::GetLastInputInfo([ref]$li)) { return }
    $idleMs = [Environment]::TickCount - [int]$li.dwTime
    if ($idleMs -ge 300000 -and $script:lastIdleTitle -ne 'idle') {
      $script:lastIdleTitle = 'idle'
      Say-Line @($script:linesIdle)
      Play-Snd '2'
    }
    if ($idleMs -lt 300000) { $script:lastIdleTitle = $null }
  } catch { }
})
$script:idleTimer.Start()

# ---------- 每 N 秒自动刷新 ----------
$script:autoTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:autoTimer.Interval = [TimeSpan]::FromSeconds([math]::Max(30, [int]$script:state.autoRefreshSec))
$script:autoTimer.Add_Tick({ Refresh-Balance })
$script:autoTimer.Start()

# 网络失败时重试更快：30 秒一次；成功时按设置走
$script:retryTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:retryTimer.Interval = [TimeSpan]::FromSeconds(30)
$script:retryTimer.Add_Tick({
  if ($null -ne $script:bgLastOk -and ((Get-Date) - $script:bgLastOk).TotalSeconds -lt 120) { $script:retryTimer.Stop(); return }
  Refresh-Balance
})

# ---------- 全局异常保险丝：任何后台异常只记日志，绝不崩进程 ----------
try {
  [System.Windows.Threading.Dispatcher]::CurrentDispatcher.add_UnhandledException({
    param($s, $e)
    Log-Line ("dispatcher-ex: " + $e.Exception.GetType().Name + " :: " + $e.Exception.Message + " @ " + $e.Exception.StackTrace)
    $e.Handled = $true
  })
} catch { }
[AppDomain]::CurrentDomain.add_UnhandledException({
  param($s, $e)
  Log-Line ("domain-ex: " + $e.ExceptionObject)
})
$ErrorActionPreference = 'Continue'

# ---------- 全局热键（可自定义） ----------
$HK_ID_REFRESH = 0xB251
$HK_ID_TOGGLE  = 0xB252
$HK_MOD = 0x0003   # MOD_CONTROL | MOD_SHIFT
$HK_VK_F9 = 0x78
$HK_VK_F10 = 0x79
$script:hkReady = $false
function Register-Hotkeys($hWnd) {
  try {
    $a = [Pet.Win]::RegisterHotKey($hWnd, $HK_ID_REFRESH, $HK_MOD, $HK_VK_F9)
    $b = [Pet.Win]::RegisterHotKey($hWnd, $HK_ID_TOGGLE, $HK_MOD, $HK_VK_F10)
    $script:hkReady = ($a -and $b)
    if (-not $script:hkReady) { Log-Line "hotkey register failed a=$a b=$b" }
  } catch { Log-Line "hotkey: $($_.Exception.Message)" }
}

# ---------- 显示 ----------
if ($diagMode) {
  $diagOut = [ordered]@{
    ps = $PSVersionTable.PSVersion.ToString()
    root = $root
    whale = (Test-Path $whalePath)
    gifFrames = $script:ruaFrames.Count
    key = [bool]$script:key
    apiProbe = $null
    linux = $false
  }
  try {
    if ($script:key) {
      $r = Invoke-RestMethod -Uri 'https://api.deepseek.com/user/balance' -Headers @{ Authorization = ("Bearer " + $script:key) } -TimeoutSec 20
      $diagOut.apiProbe = $r.balance_infos[0].total_balance
    }
  } catch { $diagOut.apiProbe = "ERR " + $_.Exception.Message }
  $diagOut | ConvertTo-Json | Write-Output
  exit 0
}

# 开机自启：默认就开着（首次运行自动注册，之后由菜单开关控制）
if (-not (Test-Path $script:vbsPath) -or -not (Test-Autostart)) {
  $on = Set-Autostart $true
  Log-Line "autostart bootstrapped: $on"
}

Update-Bubble
$win.Add_Closed({
  foreach ($tm in @($script:autoTimer, $script:retryTimer, $script:idleTimer, $script:restTimer, $script:sayTimer, $script:ruaTimer, $script:ruaPlayTimer, $script:bgPollTimer, $script:clockTimer, $script:clickTimer)) {
    try { if ($tm) { $tm.Stop() } } catch { }
  }
  try { if ($script:bgPs) { $script:bgPs.Dispose() } } catch { }
  try { if ($script:bgRunspace) { $script:bgRunspace.Dispose() } } catch { }
  try { if ($script:tray) { $script:tray.Visible = $false; $script:tray.Dispose() } } catch { }
  try {
    foreach ($k in @($script:sndOpen.Keys)) { [void][Pet.Win]::mciSendString("close snd_$k", $null, 0, [IntPtr]::Zero) }
  } catch { }
  [System.Windows.Threading.Dispatcher]::Current.Dispatcher.InvokeShutdown()
})
$win.Show()
$h = (New-Object System.Windows.Interop.WindowInteropHelper($win)).Handle
[void][Pet.Win]::ShowWindow($h, 4)
[void][Pet.Win]::SetWindowPos($h, ([IntPtr](-1)), 0, 0, 0, 0, 0x0053)
try { $script:dpiScale = [System.Windows.Media.VisualTreeHelper]::GetDpi($win).DpiScaleX } catch { }
Register-Hotkeys $h
Build-TrayMenu
Update-TrayTooltip
Update-UsageBar
Refresh-Balance
$script:retryTimer.Start()

if ($selfTest) {
  # 计时器对象先存成局部变量再挂 Tick：New-Object 直接接 .Add_Tick 会返回集合，导致 Stop() 失效
  $st = New-Object System.Windows.Threading.DispatcherTimer
  $st.Interval = [TimeSpan]::FromSeconds(3)
  $st.Add_Tick({ $st.Stop(); Invoke-ClickEffect; Say-Text '自检：点击效果已演示' })
  $st.Start()
  $quit = New-Object System.Windows.Threading.DispatcherTimer
  $quit.Interval = [TimeSpan]::FromSeconds(12)
  $quit.Add_Tick({ $quit.Stop(); $win.Close() })
  $quit.Start()
}

# 热键消息钩子：WPF 窗口没有自己的消息泵回调，用 HwndSource 挂一个
if ($script:hkReady) {
  try {
    $src = [System.Windows.Interop.HwndSource]::FromHwnd($h)
    $src.AddHook({
      param($hwnd, $msg, $wParam, $lParam, [ref]$handled)
      if ($msg -eq 0x0312) {
        $id = [int]$wParam
        if ($id -eq $HK_ID_REFRESH) { Refresh-Balance; Say-Text '已刷新（Ctrl+Shift+F9）' }
        elseif ($id -eq $HK_ID_TOGGLE) { Toggle-PetWindow }
        $handled.Value = $true
      }
      return [IntPtr]::Zero
    })
  } catch { Log-Line "hotkey hook: $($_.Exception.Message)" }
}

[System.Windows.Threading.Dispatcher]::Run()
