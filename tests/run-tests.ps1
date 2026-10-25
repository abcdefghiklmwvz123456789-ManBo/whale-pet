# 无界面回归测试：只跑纯逻辑（峰谷判定 / 下一切换点 / 时长格式）
# 用法：powershell -NoProfile -File tests\run-tests.ps1
# 设计：从 whale-pet.ps1 里**原样切片**出纯函数段来求值（不复制粘贴逻辑，避免测的和跑的不是同一份）
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$src = Join-Path $root 'whale-pet.ps1'
$text = [IO.File]::ReadAllText($src, [Text.Encoding]::UTF8)

$endMark = '# ---------- 状态 ----------'
$startMark = '$script:holidays = @('
$i1 = $text.IndexOf($startMark)
$i2 = $text.IndexOf($endMark)
if ($i1 -lt 0 -or $i2 -lt 0) { throw '切片标记找不到：whale-pet.ps1 结构变了？' }
$slice = $text.Substring($i1, $i2 - $i1)

# 也切出 timezone 解析段（Get-CnNow 用得上）
$tzStart = $text.IndexOf('$script:cnTz = $null')
if ($tzStart -lt 0) { throw '时区段找不到' }
$slice = $text.Substring($tzStart, ($text.IndexOf("function Test-IsPeakTime") - $tzStart)) + $slice
# 下一切换点 / 时长格式两段（在 Test-IsPeakTime 之后）
$nextStart = $text.IndexOf('# 下一个峰谷切换点')
$nextEnd = $text.IndexOf('# ---------- 状态 ----------')
$slice += "`n" + $text.Substring($nextStart, $nextEnd - $nextStart)

Invoke-Expression $slice

$fail = 0
function Assert-True($cond, $name) {
  if ($cond) { Write-Output "  PASS  $name" }
  else { Write-Output "  FAIL  $name"; $script:fail++ }
}
function Cn([string]$s) { [datetime]::ParseExact($s, 'yyyy-MM-dd HH:mm', $null) }

Write-Output 'peak / valley'
Assert-True (Test-IsPeakTime (Cn '2026-10-26 10:00')) 'Monday 10:00 is peak'
Assert-True (-not (Test-IsPeakTime (Cn '2026-10-26 12:30'))) 'Monday 12:30 is valley (lunch)'
Assert-True (Test-IsPeakTime (Cn '2026-10-26 17:59')) 'Monday 17:59 is peak'
Assert-True (-not (Test-IsPeakTime (Cn '2026-10-26 18:00'))) 'Monday 18:00 is valley'
Assert-True (-not (Test-IsPeakTime (Cn '2026-10-26 08:59'))) 'Monday 08:59 is valley'
Assert-True (-not (Test-IsPeakTime (Cn '2026-10-31 10:00'))) 'Saturday is always valley'
Assert-True (-not (Test-IsPeakTime (Cn '2026-10-25 10:00'))) 'Sunday is always valley'
Assert-True (-not (Test-IsPeakTime (Cn '2026-10-01 10:00'))) 'National Day (holiday) is valley'
Assert-True (-not (Test-IsPeakTime (Cn '2026-02-18 10:00'))) 'Spring Festival (holiday) is valley'
Assert-True (-not (Test-IsPeakTime (Cn '2026-01-01 15:00'))) 'New Year (holiday) is valley'

Write-Output 'next transition'
$t = Get-NextTransition (Cn '2026-10-26 08:00')
Assert-True ($null -ne $t -and $t.Peak -and $t.At -eq (Cn '2026-10-26 09:00')) 'Mon 08:00 -> peak 09:00'
Assert-True ($t.At.DayOfWeek -eq 'Monday') 'transition keeps the same day (not the UTC weekday)'
$t = Get-NextTransition (Cn '2026-10-26 11:30')
Assert-True ($null -ne $t -and -not $t.Peak -and $t.At -eq (Cn '2026-10-26 12:00')) 'Mon 11:30 -> valley 12:00'
$t = Get-NextTransition (Cn '2026-10-26 13:00')
Assert-True ($null -ne $t -and $t.Peak -and $t.At -eq (Cn '2026-10-26 14:00')) 'Mon 13:00 -> peak 14:00'
$t = Get-NextTransition (Cn '2026-10-26 19:00')
Assert-True ($null -ne $t -and $t.Peak -and $t.At -eq (Cn '2026-10-27 09:00')) 'Mon 19:00 -> next day 09:00'
$t = Get-NextTransition (Cn '2026-10-30 19:00')
Assert-True ($null -ne $t -and $t.Peak -and $t.At -eq (Cn '2026-11-02 09:00')) 'Fri 19:00 -> Monday 09:00 (skips weekend)'
# 中秋 09-26 是周六：假期里全天谷价，下一个切换点就是 09-28（周一）09:00
$t = Get-NextTransition (Cn '2026-09-25 19:00')
Assert-True ($null -ne $t -and $t.Peak -and $t.At -eq (Cn '2026-09-28 09:00')) 'after Mid-Autumn -> Monday 09:00'

Write-Output 'format'
Assert-True ((Format-Span ([timespan]'01:02:03')) -eq '1h02m') 'span >= 1h'
Assert-True ((Format-Span ([timespan]'00:02:09')) -eq '2m09s') 'span < 1h'
Assert-True ((Format-Span ([timespan]'-00:00:05')) -eq '0m00s') 'negative clamps to zero'

Write-Output ''
if ($fail -eq 0) { Write-Output 'ALL TESTS PASSED'; exit 0 } else { Write-Output "$fail TEST(S) FAILED"; exit 1 }
