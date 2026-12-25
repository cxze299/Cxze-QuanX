#!/usr/bin/env pwsh
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$repoRoot = Split-Path -Parent $PSScriptRoot
$utf8NoBom = [System.Text.UTF8Encoding]::new($false)

function Ensure-Dir([string]$path) {
  if (-not (Test-Path $path)) {
    New-Item -ItemType Directory -Path $path -Force | Out-Null
  }
}

function Download-Asset([string]$url, [string]$relPath) {
  $dest = Join-Path $repoRoot $relPath
  Ensure-Dir (Split-Path -Parent $dest)
  $lastErr = $null
  for ($attempt = 1; $attempt -le 2; $attempt++) {
    try {
      $tmp = "$dest.tmp"
      Invoke-WebRequest -Uri $url -OutFile $tmp -UseBasicParsing -TimeoutSec 25
      $len = (Get-Item $tmp).Length
      if ($len -lt 10) {
        Remove-Item $tmp -Force -ErrorAction SilentlyContinue
        throw "Empty file ($len bytes)"
      }
      Move-Item -Path $tmp -Destination $dest -Force
      Write-Host "[OK] $relPath ($len B)"
      return
    } catch {
      $lastErr = $_
      if ($attempt -lt 2) { Start-Sleep -Milliseconds 400 }
    }
  }
  if (Test-Path $dest) {
    Write-Warning "[WARN] Skip updating $relPath (keep existing local copy): $($lastErr.Exception.Message)"
  } else {
    throw "Failed initial download $url -> $relPath : $($lastErr.Exception.Message)"
  }
}

function Fetch-Lines([string]$url) {
  for ($attempt = 1; $attempt -le 2; $attempt++) {
    try {
      $content = (Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 25).Content
      return ($content -split "`r?`n")
    } catch {
      if ($attempt -lt 2) {
        Start-Sleep -Milliseconds 400
      } else {
        Write-Warning "[WARN] Failed to fetch $url : $($_.Exception.Message)"
      }
    }
  }
  return @()
}

function ConvertTo-QxRules([string[]]$rawLines, [string]$policyName, [string[]]$excludeDomains = @()) {
  $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
  $out = [System.Collections.Generic.List[string]]::new()
  $excludeSet = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
  foreach ($d in $excludeDomains) { [void]$excludeSet.Add($d) }

  $typeMap = @{
    "HOST"            = "host"
    "DOMAIN"          = "host"
    "HOST-SUFFIX"     = "host-suffix"
    "DOMAIN-SUFFIX"   = "host-suffix"
    "HOST-KEYWORD"    = "host-keyword"
    "DOMAIN-KEYWORD"  = "host-keyword"
    "HOST-WILDCARD"   = "host-wildcard"
    "DOMAIN-WILDCARD" = "host-wildcard"
    "USER-AGENT"      = "user-agent"
    "IP-CIDR"         = "ip-cidr"
    "IP6-CIDR"        = "ip6-cidr"
    "IP-CIDR6"        = "ip6-cidr"
    "IP-ASN"          = "ip-asn"
    "GEOIP"           = "geoip"
  }

  foreach ($r in $rawLines) {
    $line = $r.Trim()
    if ($line -eq '' -or $line.StartsWith('#') -or $line.StartsWith(';') -or $line.StartsWith('//')) { continue }
    $parts = $line -split ','
    if ($parts.Count -lt 2) { continue }
    $rawType = $parts[0].Trim().ToUpperInvariant()
    if (-not $typeMap.ContainsKey($rawType)) { continue }
    $qxType = $typeMap[$rawType]
    $val = $parts[1].Trim()
    if ($val -eq '') { continue }
    if ($excludeSet.Contains($val)) { continue }

    if ($qxType -eq "host" -and $val -match '^\d{1,3}(\.\d{1,3}){3}$') {
      $formatted = "ip-cidr, $val/32, $policyName, no-resolve"
    } elseif ($qxType -in @("ip-cidr", "ip6-cidr", "ip-asn")) {
      $formatted = "$qxType, $val, $policyName, no-resolve"
    } else {
      $formatted = "$qxType, $val, $policyName"
    }
    if ($seen.Add($formatted)) {
      $out.Add($formatted)
    }
  }
  return $out
}

function Write-RuleFile([string]$relPath, [string]$header, [string[]]$rules, [string[]]$excludeDomains = @()) {
  $dest = Join-Path $repoRoot $relPath
  if ($rules.Count -eq 0 -and (Test-Path $dest)) {
    Write-Warning "[WARN] 0 rules merged for $relPath, keeping existing file."
    return
  }
  $finalRules = $rules
  if (Test-Path $dest) {
    $existingLines = [System.IO.File]::ReadAllLines($dest, $utf8NoBom) | Where-Object { $_ -ne '' -and -not $_.StartsWith('#') }
    if ($existingLines.Count -gt 50 -and $rules.Count -lt [int]($existingLines.Count * 0.8)) {
      Write-Warning "[WARN] Upstream fetch partial ($($rules.Count) < 80% of $($existingLines.Count)) for $relPath; merging with existing rules safely."
      $excludeSet = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
      foreach ($d in $excludeDomains) { [void]$excludeSet.Add($d) }
      $seen = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
      $merged = [System.Collections.Generic.List[string]]::new()
      foreach ($line in ($rules + $existingLines)) {
        $parts = $line -split ','
        if ($parts.Count -ge 2) {
          $val = $parts[1].Trim()
          if ($excludeSet.Contains($val)) { continue }
          if ($parts[0].Trim().ToLowerInvariant() -eq "host" -and $val -match '^\d{1,3}(\.\d{1,3}){3}$') {
            $line = "ip-cidr, $val/32, $($parts[2].Trim()), no-resolve"
          }
        }
        if ($seen.Add($line.Trim())) { $merged.Add($line.Trim()) }
      }
      $finalRules = $merged.ToArray()
    }
  }
  $text = ($header.TrimEnd() + "`n" + ($finalRules -join "`n") + "`n")
  [System.IO.File]::WriteAllText($dest, $text, $utf8NoBom)
  Write-Host "[RULE] $relPath -> $($finalRules.Count) rules"
}

# 1. Sync Koolson/Qure icons
$icons = @(
  "Global.png", "Proxy.png", "Available.png", "Bot.png", "Auto.png",
  "Singapore.png", "United_States.png", "Hong_Kong.png", "Japan.png", "World_Map.png",
  "YouTube.png", "ChatGPT.png", "TikTok.png", "Netflix.png", "Disney+.png",
  "Apple.png", "Advertising.png", "Final.png",
  "PayPal.png", "Telegram.png", "Steam.png", "Microsoft.png", "GitHub.png",
  "Google.png", "Spotify.png", "Twitter.png", "App_Store.png"
)
foreach ($ic in $icons) {
  $enc = [System.Uri]::EscapeDataString($ic)
  Download-Asset "https://raw.githubusercontent.com/Koolson/Qure/master/IconSet/Color/$enc" "icons/$ic"
}

# 2. Sync upstream JS scripts and static mock JSON
$scripts = @{
  "scripts/parser/resource-parser.js"        = "https://raw.githubusercontent.com/KOP-XIAO/QuantumultX/master/Scripts/resource-parser.js"
  "scripts/youtube/youtube.response.js"      = "https://raw.githubusercontent.com/Maasea/sgmodule/master/Script/Youtube/youtube.response.js"
  "scripts/bilibili/bilibili-json.js"        = "https://raw.githubusercontent.com/app2smile/rules/master/js/bilibili-json.js"
  "scripts/bilibili/bilibili-proto.js"       = "https://raw.githubusercontent.com/app2smile/rules/master/js/bilibili-proto.js"
  "scripts/tieba/tieba-json.js"              = "https://raw.githubusercontent.com/app2smile/rules/master/js/tieba-json.js"
  "scripts/tieba/tieba-proto.js"             = "https://raw.githubusercontent.com/app2smile/rules/master/js/tieba-proto.js"
  "scripts/xiaohongshu/xiaohongshu.js"       = "https://raw.githubusercontent.com/fmz200/wool_scripts/main/Scripts/xiaohongshu/xiaohongshu.js"
  "scripts/taobao/taobao.js"                 = "https://raw.githubusercontent.com/Reukix/ukix/refs/heads/main/js/adblock/taobao.js"
  "scripts/pinduoduo/pinduoduo.js"           = "https://raw.githubusercontent.com/Reukix/ukix/refs/heads/main/js/adblock/pinduoduo.js"
  "scripts/spotify/Spotify-proto.js"         = "https://raw.githubusercontent.com/Reukix/ukix/refs/heads/main/js/Spotify-proto.js"
  "scripts/spotify/Spotify-home.js"          = "https://raw.githubusercontent.com/Reukix/ukix/refs/heads/main/js/Spotify-home.js"
  "scripts/spotify/Spotify-search.js"        = "https://raw.githubusercontent.com/Reukix/ukix/refs/heads/main/js/Spotify-search.js"
  "scripts/spotify/Spotify-lyrics.js"        = "https://raw.githubusercontent.com/Reukix/ukix/refs/heads/main/js/Spotify-lyrics.js"
  "scripts/duolingo/lingoDuo-xaM.js"         = "https://raw.githubusercontent.com/TAKAGIVEGETA/MyScripts/main/lingoDuo/lingoDuo-xaM.js"
  "scripts/x/X_ads.js"                       = "https://raw.githubusercontent.com/fmz200/wool_scripts/main/Scripts/X/X_ads.js"
  "scripts/cleaner/baozimh.js"               = "https://lowertop.github.io/Shadowrocket-First/JS/baozimh.js"
  "scripts/wechat/UnblockURLinWeChat.js"     = "https://raw.githubusercontent.com/zZPiglet/Task/master/asset/UnblockURLinWeChat.js"
  "scripts/applet/eleme.js"                  = "https://raw.githubusercontent.com/zirawell/R-Store/main/Res/Scripts/AntiAd/eleme.js"
  "scripts/applet/wechatApplet.js"           = "https://raw.githubusercontent.com/zirawell/R-Store/main/Res/Scripts/AntiAd/wechatApplet.js"
  "scripts/applet/meituanwm.js"              = "https://raw.githubusercontent.com/zirawell/R-Store/main/Res/Scripts/AntiAd/meituanwm.js"
  "scripts/applet/manner.js"                 = "https://raw.githubusercontent.com/zirawell/R-Store/main/Res/Scripts/AntiAd/manner.js"
  "scripts/applet/zsgj.js"                   = "https://raw.githubusercontent.com/zirawell/R-Store/main/Res/Scripts/AntiAd/zsgj.js"
  "scripts/applet/cotti.js"                  = "https://raw.githubusercontent.com/zirawell/R-Store/main/Res/Scripts/AntiAd/cotti.js"
  "scripts/applet/qmai.js"                   = "https://raw.githubusercontent.com/zirawell/R-Store/main/Res/Scripts/AntiAd/qmai.js"
  "scripts/applet/wjx.js"                    = "https://raw.githubusercontent.com/zirawell/R-Store/main/Res/Scripts/AntiAd/wjx.js"
  "scripts/applet/yunda.js"                  = "https://raw.githubusercontent.com/zirawell/R-Store/main/Res/Scripts/AntiAd/yunda.js"
  "scripts/applet/foliday.js"                = "https://raw.githubusercontent.com/zirawell/R-Store/main/Res/Scripts/AntiAd/foliday.js"
  "scripts/applet/cmbcc.js"                  = "https://raw.githubusercontent.com/zirawell/R-Store/main/Res/Scripts/AntiAd/cmbcc.js"
  "scripts/applet/freshippo.js"              = "https://raw.githubusercontent.com/zirawell/R-Store/main/Res/Scripts/AntiAd/freshippo.js"
  "scripts/applet/tflj.js"                   = "https://raw.githubusercontent.com/zirawell/R-Store/main/Res/Scripts/AntiAd/tflj.js"
  "scripts/applet/ccbHome.js"                = "https://raw.githubusercontent.com/zirawell/R-Store/main/Res/Scripts/AntiAd/ccbHome.js"
  "scripts/applet/zhuanzhuan.js"             = "https://raw.githubusercontent.com/zirawell/R-Store/main/Res/Scripts/AntiAd/zhuanzhuan.js"
  "scripts/applet/hengdian.json"             = "https://raw.githubusercontent.com/zirawell/R-Store/main/Res/Data/hengdian.json"
  "scripts/applet/mt_aggregate.json"         = "https://raw.githubusercontent.com/zirawell/R-Store/main/Res/Data/mt_aggregate.json"
  "scripts/tools/sub-store-0.min.js"         = "https://github.com/sub-store-org/Sub-Store/releases/latest/download/sub-store-0.min.js"
  "scripts/tools/sub-store-1.min.js"         = "https://github.com/sub-store-org/Sub-Store/releases/latest/download/sub-store-1.min.js"
  "scripts/tools/cron-sync-artifacts.min.js" = "https://github.com/sub-store-org/Sub-Store/releases/latest/download/cron-sync-artifacts.min.js"
  "scripts/tools/script-hub.js"              = "https://raw.githubusercontent.com/Script-Hub-Org/Script-Hub/main/script-hub.js"
  "scripts/tools/Rewrite-Parser.js"          = "https://raw.githubusercontent.com/Script-Hub-Org/Script-Hub/main/Rewrite-Parser.js"
  "scripts/tools/rule-parser.js"             = "https://raw.githubusercontent.com/Script-Hub-Org/Script-Hub/main/rule-parser.js"
  "scripts/tools/script-converter.js"        = "https://raw.githubusercontent.com/Script-Hub-Org/Script-Hub/main/script-converter.js"
  "scripts/tools/subscribe.js"               = "https://raw.githubusercontent.com/huskydsb/Shadowrocket/main/Scripts/subscribe.js"
  "scripts/tools/IP_API.js"                  = "https://raw.githubusercontent.com/KOP-XIAO/QuantumultX/master/Scripts/IP_API.js"
  "scripts/tools/streaming-ui-check.js"      = "https://raw.githubusercontent.com/KOP-XIAO/QuantumultX/master/Scripts/streaming-ui-check.js"
  "scripts/adunion/adsense.js"               = "https://raw.githubusercontent.com/zirawell/R-Store/main/Res/Scripts/AntiAd/adsense.js"
  "scripts/12306/12306.js"                   = "https://raw.githubusercontent.com/ddgksf2013/Scripts/master/12306.js"
  "scripts/12306/mgw.js"                     = "https://raw.githubusercontent.com/zirawell/R-Store/main/Res/Scripts/AntiAd/mgw.js"
  "scripts/zhihu/zhihu.js"                   = "https://raw.githubusercontent.com/zirawell/R-Store/main/Res/Scripts/AntiAd/zhihu.js"
  "scripts/weibo/weibo.js"                   = "https://raw.githubusercontent.com/zirawell/R-Store/main/Res/Scripts/AntiAd/weibo.js"
  "scripts/jd/jingdong.js"                   = "https://raw.githubusercontent.com/fmz200/wool_scripts/main/Scripts/jingdong/jingdong.js"
  "scripts/cainiao/cainiao.js"               = "https://raw.githubusercontent.com/zirawell/R-Store/main/Res/Scripts/AntiAd/cainiao.js"
  "scripts/netease/163youdao.js"             = "https://raw.githubusercontent.com/zirawell/R-Store/main/Res/Scripts/AntiAd/163youdao.js"
  "scripts/quark/quark.js"                   = "https://raw.githubusercontent.com/zirawell/R-Store/main/Res/Scripts/AntiAd/quark.js"
}
foreach ($kv in $scripts.GetEnumerator()) {
  Download-Asset $kv.Value $kv.Key
}

# 3. Sync & merge rule lists (blackmatrix7 + active daily-updated ACL4SSR)
Ensure-Dir (Join-Path $repoRoot "rules")

$multiRuleSources = @{
  "rules/Lan.list" = @{
    policy = "direct"; desc = "LAN Direct (blackmatrix7)"
    urls = @("https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Lan/Lan.list")
  }
  "rules/Google.list" = @{
    policy = "Google"; desc = "Google Services (blackmatrix7 + ACL4SSR)"
    urls = @(
      "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Google/Google.list",
      "https://raw.githubusercontent.com/ACL4SSR/ACL4SSR/master/Clash/Ruleset/Google.list"
    )
  }
  "rules/Netflix.list" = @{
    policy = "Netflix"; desc = "Netflix (blackmatrix7 + ACL4SSR)"
    urls = @(
      "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Netflix/Netflix.list",
      "https://raw.githubusercontent.com/ACL4SSR/ACL4SSR/master/Clash/Ruleset/Netflix.list"
    )
  }
  "rules/Disney.list" = @{
    policy = "Disney"; desc = "Disney+ (blackmatrix7 + ACL4SSR)"
    urls = @(
      "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Disney/Disney.list",
      "https://raw.githubusercontent.com/ACL4SSR/ACL4SSR/master/Clash/Ruleset/DisneyPlus.list"
    )
  }
  "rules/Spotify.list" = @{
    policy = "Spotify"; desc = "Spotify (blackmatrix7 + ACL4SSR)"
    urls = @(
      "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Spotify/Spotify.list",
      "https://raw.githubusercontent.com/ACL4SSR/ACL4SSR/master/Clash/Ruleset/Spotify.list"
    )
  }
  "rules/Telegram.list" = @{
    policy = "Telegram"; desc = "Telegram (blackmatrix7 + ACL4SSR)"
    urls = @(
      "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Telegram/Telegram.list",
      "https://raw.githubusercontent.com/ACL4SSR/ACL4SSR/master/Clash/Telegram.list"
    )
  }
  "rules/Apple.list" = @{
    policy = "Apple"; desc = "Apple Services (blackmatrix7 + ACL4SSR)"
    urls = @(
      "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Apple/Apple.list",
      "https://raw.githubusercontent.com/ACL4SSR/ACL4SSR/master/Clash/Apple.list"
    )
  }
  "rules/WeChat.list" = @{
    policy = "direct"; desc = "WeChat Direct (blackmatrix7)"
    urls = @("https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/WeChat/WeChat.list")
  }
  "rules/China.list" = @{
    policy = "direct"; desc = "China Direct (blackmatrix7 + ACL4SSR)"
    urls = @(
      "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/China/China.list",
      "https://raw.githubusercontent.com/ACL4SSR/ACL4SSR/master/Clash/ChinaDomain.list"
    )
  }
  "rules/Steam.list" = @{
    policy = "Steam"; desc = "Steam Store & Community (blackmatrix7)"
    urls = @("https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Steam/Steam.list")
  }
  "rules/Microsoft.list" = @{
    policy = "Microsoft"; desc = "Microsoft & Authenticator (blackmatrix7 + ACL4SSR)"
    urls = @(
      "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Microsoft/Microsoft.list",
      "https://raw.githubusercontent.com/ACL4SSR/ACL4SSR/master/Clash/Ruleset/Microsoft.list"
    )
  }
}

$googleCustom = @(
  "HOST-SUFFIX, earth.google.com, Google",
  "HOST-SUFFIX, kh.google.com, Google",
  "HOST-SUFFIX, khm.google.com, Google",
  "HOST-SUFFIX, khmdb.google.com, Google",
  "HOST-SUFFIX, fitness.googleapis.com, Google",
  "HOST-SUFFIX, 1e100.net, Google",
  "HOST-SUFFIX, gvt1.com, Google",
  "HOST-SUFFIX, gvt2.com, Google",
  "HOST-SUFFIX, xn--ngstr-lra8j.com, Google",
  "HOST-SUFFIX, googleapis.cn, Google",
  "HOST-SUFFIX, gstatic.cn, Google"
)

foreach ($kv in $multiRuleSources.GetEnumerator()) {
  $raw = @()
  if ($kv.Key -eq "rules/Google.list") { $raw += $googleCustom }
  foreach ($u in $kv.Value.urls) {
    $raw += Fetch-Lines $u
  }
  $rules = ConvertTo-QxRules $raw $kv.Value.policy
  if ($kv.Key -eq "rules/China.list") {
    $rules = @($rules | Where-Object { $_ -ne "host-suffix, cn, direct" }) + @("host-suffix, cn, direct")
  }
  Write-RuleFile $kv.Key "# $($kv.Value.desc)" $rules
}

# ProxyGFW.list (ACL4SSR + 18comic/JMComic mirrors & image CDNs)
$gfwRaw = Fetch-Lines "https://raw.githubusercontent.com/ACL4SSR/ACL4SSR/master/Clash/ProxyGFWlist.list"
$gfwCustom = @(
  "HOST-SUFFIX, 18comic.vip, MainProxy",
  "HOST-SUFFIX, 18comic.org, MainProxy",
  "HOST-SUFFIX, 18comic.ink, MainProxy",
  "HOST-SUFFIX, 18comic.tw, MainProxy",
  "HOST-SUFFIX, jmcomic.me, MainProxy",
  "HOST-SUFFIX, jmcomic1.me, MainProxy",
  "HOST-SUFFIX, jmcomic2.me, MainProxy",
  "HOST-SUFFIX, jmcomic3.me, MainProxy",
  "HOST-SUFFIX, jmcomicgo.org, MainProxy",
  "HOST-SUFFIX, jm365.work, MainProxy",
  "HOST-SUFFIX, jm365.xyz, MainProxy",
  "HOST-SUFFIX, jm-comic.club, MainProxy",
  "HOST-SUFFIX, jm-comic1.club, MainProxy",
  "HOST-SUFFIX, jm-comic2.cc, MainProxy",
  "HOST-SUFFIX, jm-comic3.cc, MainProxy",
  "HOST-SUFFIX, jmdanjonproxy.vip, MainProxy",
  "HOST-SUFFIX, jmdanjonproxy.xyz, MainProxy",
  "HOST-SUFFIX, jmapiproxy3.cc, MainProxy",
  "HOST-SUFFIX, cdnutc.club, MainProxy",
  "HOST-SUFFIX, cdnutc.cc, MainProxy",
  "HOST-SUFFIX, cdnutc.me, MainProxy",
  "HOST-SUFFIX, cdngwc.net, MainProxy",
  "HOST-SUFFIX, cdngwc.club, MainProxy",
  "HOST-SUFFIX, missav.ws, MainProxy",
  "HOST-SUFFIX, missav.ai, MainProxy",
  "HOST-SUFFIX, missav.live, MainProxy",
  "HOST-SUFFIX, jable.tv, MainProxy",
  "HOST-SUFFIX, javdb.com, MainProxy",
  "HOST-SUFFIX, javbus.com, MainProxy",
  "HOST-SUFFIX, supjav.com, MainProxy",
  "HOST-SUFFIX, netflav.com, MainProxy",
  "HOST-SUFFIX, njav.tv, MainProxy",
  "HOST-SUFFIX, javday.tv, MainProxy",
  "HOST-SUFFIX, hanime1.me, MainProxy",
  "HOST-SUFFIX, rou.video, MainProxy",
  "HOST-SUFFIX, rouman5.com, MainProxy",
  "HOST-SUFFIX, wnacg.com, MainProxy",
  "HOST-SUFFIX, wnacg.org, MainProxy",
  "HOST-SUFFIX, manhuapica.com, MainProxy",
  "HOST-SUFFIX, hitomi.la, MainProxy",
  "HOST-SUFFIX, spankbang.com, MainProxy",
  "HOST-SUFFIX, eporner.com, MainProxy",
  "HOST-SUFFIX, avple.tv, MainProxy",
  "HOST-SUFFIX, xchina.co, MainProxy",
  "HOST-SUFFIX, nytimes.com, MainProxy",
  "HOST-SUFFIX, nyt.com, MainProxy",
  "HOST-SUFFIX, wsj.com, MainProxy",
  "HOST-SUFFIX, bloomberg.com, MainProxy",
  "HOST-SUFFIX, reuters.com, MainProxy",
  "HOST-SUFFIX, ft.com, MainProxy",
  "HOST-SUFFIX, economist.com, MainProxy",
  "HOST-SUFFIX, bbc.com, MainProxy",
  "HOST-SUFFIX, bbc.co.uk, MainProxy",
  "HOST-SUFFIX, bbci.co.uk, MainProxy",
  "HOST-SUFFIX, theguardian.com, MainProxy",
  "HOST-SUFFIX, cnn.com, MainProxy",
  "HOST-SUFFIX, theverge.com, MainProxy",
  "HOST-SUFFIX, wired.com, MainProxy",
  "HOST-SUFFIX, techcrunch.com, MainProxy",
  "HOST-SUFFIX, arstechnica.com, MainProxy",
  "HOST-SUFFIX, macrumors.com, MainProxy",
  "HOST-SUFFIX, 9to5mac.com, MainProxy",
  "HOST-SUFFIX, rottentomatoes.com, MainProxy",
  "HOST-SUFFIX, goodreads.com, MainProxy",
  "HOST-SUFFIX, patreon.com, MainProxy",
  "HOST-SUFFIX, ko-fi.com, MainProxy",
  "HOST-SUFFIX, gumroad.com, MainProxy",
  "HOST-SUFFIX, linktr.ee, MainProxy",
  "HOST-SUFFIX, bit.ly, MainProxy",
  "HOST-SUFFIX, tinyurl.com, MainProxy",
  "HOST-SUFFIX, mega.nz, MainProxy",
  "HOST-SUFFIX, mega.io, MainProxy",
  "HOST-SUFFIX, mediafire.com, MainProxy",
  "HOST-SUFFIX, dropbox.com, MainProxy",
  "HOST-SUFFIX, dropboxusercontent.com, MainProxy",
  "HOST-SUFFIX, 1drv.ms, MainProxy"
)
$gfwRules = ConvertTo-QxRules ($gfwCustom + $gfwRaw) "MainProxy"
Write-RuleFile "rules/ProxyGFW.list" "# GFWList (ACL4SSR + 18comic/JMComic mirrors pre-compiled to QX native)" $gfwRules

# TikTok.list (pure overseas, exclude CN snssdk.com & ipstatp.com)
$tiktokRaw = @()
$tiktokRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/TikTok/TikTok.list"
$tiktokRaw += Fetch-Lines "https://raw.githubusercontent.com/ACL4SSR/ACL4SSR/master/Clash/Ruleset/TikTok.list"
$tiktokCustom = @(
  "HOST-SUFFIX, tiktokv.eu, TikTok",
  "HOST-SUFFIX, tiktokcdn-eu.com, TikTok",
  "HOST-SUFFIX, ttwstatic.com, TikTok",
  "HOST-SUFFIX, byteoversea.net, TikTok",
  "HOST-SUFFIX, byteintl.com, TikTok",
  "HOST-SUFFIX, ibytedapm.com, TikTok"
)
$tiktokRules = ConvertTo-QxRules ($tiktokCustom + $tiktokRaw) "TikTok" @("snssdk.com", "ipstatp.com")
Write-RuleFile "rules/TikTok.list" "# TikTok Overseas Pure (excluded CN snssdk.com & ipstatp.com)" $tiktokRules

# YouTube.list
$ytRaw = @()
$ytRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/YouTube/YouTube.list"
$ytRaw += Fetch-Lines "https://raw.githubusercontent.com/ACL4SSR/ACL4SSR/master/Clash/Ruleset/YouTube.list"
$ytCustom = @(
  "HOST, youtubei.googleapis.com, YouTube",
  "HOST-SUFFIX, googlevideo.com, YouTube",
  "HOST-SUFFIX, youtube.com, YouTube",
  "HOST-SUFFIX, ytimg.com, YouTube",
  "HOST-SUFFIX, youtu.be, YouTube",
  "HOST-SUFFIX, ggpht.com, YouTube",
  "HOST, music.youtube.com, YouTube",
  "HOST-SUFFIX, youtubemusic.com, YouTube",
  "HOST-SUFFIX, youtube-nocookie.com, YouTube",
  "HOST-SUFFIX, youtubeeducation.com, YouTube",
  "HOST-SUFFIX, youtubekids.com, YouTube",
  "HOST-SUFFIX, yt3.ggpht.com, YouTube",
  "HOST-SUFFIX, youtubeembeddedplayer.googleapis.com, YouTube",
  "HOST-SUFFIX, yt-video-upload.l.google.com, YouTube",
  "HOST-SUFFIX, widevine.com, YouTube"
)
$ytRules = ConvertTo-QxRules ($ytCustom + $ytRaw) "YouTube"
Write-RuleFile "rules/YouTube.list" "# YouTube (blackmatrix7 + ACL4SSR + core)" $ytRules

# AI.list
$aiRaw = @()
$aiRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/OpenAI/OpenAI.list"
$aiRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Claude/Claude.list"
$aiRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Gemini/Gemini.list"
$aiRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Anthropic/Anthropic.list"
$aiRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Copilot/Copilot.list"
$aiRaw += Fetch-Lines "https://raw.githubusercontent.com/fmz200/wool_scripts/main/Loon/rule/AI.list"
$aiRaw += Fetch-Lines "https://raw.githubusercontent.com/ACL4SSR/ACL4SSR/master/Clash/Ruleset/AI.list"
$aiRaw += Fetch-Lines "https://raw.githubusercontent.com/ddgksf2013/Filter/master/AppleIntelligence.list"
$aiCustom = @(
  "HOST-SUFFIX, chatgpt.com, AI",
  "HOST-SUFFIX, openai.com, AI",
  "HOST-SUFFIX, oaistatic.com, AI",
  "HOST-SUFFIX, oaiusercontent.com, AI",
  "HOST-SUFFIX, sora.com, AI",
  "HOST-SUFFIX, auth0.com, AI",
  "HOST-SUFFIX, livekit.cloud, AI",
  "HOST-SUFFIX, claude.ai, AI",
  "HOST-SUFFIX, anthropic.com, AI",
  "HOST-SUFFIX, claudeusercontent.com, AI",
  "HOST-SUFFIX, perplexity.ai, AI",
  "HOST-SUFFIX, grok.com, AI",
  "HOST-SUFFIX, x.ai, AI",
  "HOST-SUFFIX, gemini.google.com, AI",
  "HOST-SUFFIX, aistudio.google.com, AI",
  "HOST-SUFFIX, notebooklm.google.com, AI",
  "HOST-SUFFIX, notebooklm.google, AI",
  "HOST-SUFFIX, labs.google, AI",
  "HOST-SUFFIX, labs.google.com, AI",
  "HOST-SUFFIX, proactivebackend-pa.googleapis.com, AI",
  "HOST-SUFFIX, alkalimakersuite-pa.clients6.google.com, AI",
  "HOST-SUFFIX, aisandbox-pa.googleapis.com, AI",
  "HOST-SUFFIX, deepmind.com, AI",
  "HOST-SUFFIX, deepmind.google, AI",
  "HOST-SUFFIX, generativelanguage.googleapis.com, AI",
  "HOST-SUFFIX, chatboxai.app, AI",
  "HOST-SUFFIX, t3.chat, AI",
  "HOST-SUFFIX, t3.gg, AI",
  "HOST-SUFFIX, openrouter.ai, AI",
  "HOST-SUFFIX, groq.com, AI",
  "HOST-SUFFIX, together.ai, AI",
  "HOST-SUFFIX, fireworks.ai, AI",
  "HOST-SUFFIX, mistral.ai, AI",
  "HOST-SUFFIX, cohere.ai, AI",
  "HOST-SUFFIX, replicate.com, AI",
  "HOST-SUFFIX, huggingface.co, AI",
  "HOST-SUFFIX, hf.co, AI",
  "HOST-SUFFIX, statsigapi.net, AI",
  "HOST, api.statsig.com, AI",
  "HOST-SUFFIX, featuregates.org, AI",
  "HOST-SUFFIX, arkoselabs.com, AI",
  "HOST-SUFFIX, intercom.io, AI",
  "HOST-SUFFIX, intercomcdn.com, AI",
  "HOST-SUFFIX, robinfrontend-pa.googleapis.com, AI",
  "HOST-SUFFIX, makersuite.google.com, AI",
  "HOST-SUFFIX, jules.google, AI",
  "HOST-SUFFIX, jules.google.com, AI",
  "HOST-SUFFIX, scone-pa.googleapis.com, AI",
  "HOST-SUFFIX, bard.google.com, AI",
  "HOST-SUFFIX, gemini.google, AI",
  "HOST-SUFFIX, gemini.googleapis.com, AI",
  "HOST-SUFFIX, notebooklm-pa.googleapis.com, AI",
  "HOST-SUFFIX, notebooklm.googleapis.com, AI",
  "HOST-SUFFIX, opal.google.com, AI",
  "HOST-SUFFIX, idx.google.com, AI",
  "HOST-SUFFIX, firebase.studio, AI",
  "HOST-SUFFIX, stitch.withgoogle.com, AI",
  "HOST-SUFFIX, mariner.google, AI",
  "HOST-SUFFIX, ai.google.dev, AI",
  "HOST-SUFFIX, makersuite-pa.clients6.google.com, AI",
  "HOST-SUFFIX, api.x.ai, AI",
  "HOST-SUFFIX, grok.x.com, AI",
  "HOST-SUFFIX, assets.grok.com, AI",
  "HOST-SUFFIX, imagine.grok.com, AI",
  "HOST-SUFFIX, pplx.ai, AI",
  "HOST-SUFFIX, openaiapi-site.azureedge.net, AI",
  "HOST-SUFFIX, cursor.sh, AI",
  "HOST-SUFFIX, cursor.com, AI",
  "HOST-SUFFIX, cursorapi.com, AI",
  "HOST-SUFFIX, codeium.com, AI",
  "HOST-SUFFIX, windsurf.com, AI",
  "HOST-SUFFIX, v0.dev, AI",
  "HOST-SUFFIX, lovable.dev, AI",
  "HOST-SUFFIX, bolt.new, AI",
  "HOST-SUFFIX, poe.com, AI",
  "HOST-SUFFIX, poecdn.net, AI",
  "HOST-SUFFIX, elevenlabs.io, AI",
  "HOST-SUFFIX, suno.com, AI",
  "HOST-SUFFIX, suno.ai, AI",
  "HOST-SUFFIX, midjourney.com, AI",
  "HOST-SUFFIX, civitai.com, AI",
  "HOST-SUFFIX, dify.ai, AI"
)
$aiRules = ConvertTo-QxRules ($aiCustom + $aiRaw) "AI"
Write-RuleFile "rules/AI.list" "# AI Aggregated (OpenAI / Claude / Gemini / Grok / Perplexity / ACL4SSR)" $aiRules

# AdBlock.list
$whitelist = @(
  "umeng.com", "p3-ad-sign.byteimg.com", "luckincoffee.com", "lkcoffee.com",
  "luckincoffeecdn.com", "apiluckin.com", "abchina.com", "abchina.com.cn",
  "openabchina.com", "www.baidu.com", "www.163.com", "yunbusiness.ccb.com",
  "id6.me", "bsb.prts.cc", "talk.cmsv.space", "zust.edu.cn", "mouss.synology.me",
  "cmsv.space", "restinhim.online", "ovcm.net", "qzxypt.com", "qzxy.com",
  "wxh.wo.cn", "gate.lagou.com", "www.abchina.com.cn", "www.shanbay.com",
  "login-service.mobile-bank.psbc.com", "mobile-bank.psbc.com",
  "easy-login.10099.com.cn", "open.e.189.cn",
  "synology.com", "synology.cn", "quickconnect.to", "quickconnect.cn",
  "moonshot.cn", "kimi.moonshot.cn", "icbc.com.cn", "mybank.cn", "95516.com",
  "unionpay.com", "zjrcu.com", "12306.cn", "zjzwfw.gov.cn", "122.gov.cn",
  "chsi.com.cn", "todesk.com", "oray.com", "oray.net", "bambulab.cn",
  "bambulab.com", "jlc.com", "szlcsc.com", "midea.com", "ruijie.com.cn",
  "heytap.com", "5eplay.com", "pwesports.cn", "youpin898.com", "quark.cn",
  "xunlei.com", "dingtalk.com", "wps.cn", "chaoxing.com", "zhihuishu.com",
  "zerotier.com", "rustdesk.com", "hsbc.com.hk", "hsbc.com", "bochk.com",
  "za.group", "alipayhk.com", "alipay.hk", "octopus.com.hk",
  "ynuf.alipay.com", "sdk.open-track.alipay.com", "mdap.alipay.com", "amdc.alipay.com",
  "wedevote.com", "wd.bible", "wdbook.com",
  "ad.12306.cn", "sdkapp.uve.weibo.com", "adgw.alipay.com", "mobiledc.stable.alipay.net",
  "rtms.alipay.com", "loggw.alipay.com", "dns.weixin.qq.com.cn", "dns.weixin.qq.com",
  "analytics.95516.com", "tysdk.95516.com", "apm.abchina.com.cn", "firefly.abchina.com.cn",
  "imc.abchina.com.cn", "mb.cdn-static.abchina.com.cn", "mobileapm.icbc.com.cn",
  "pageviewp.icbc.com.cn", "adv.ccb.com", "app.adjust.com", "app.appsflyer.com",
  "bdtj.tagtic.cn", "log.mmstat.com", "sycm.mmstat.com", "bilivideo.cn", "bilivideo.com",
  "blog.google", "googletraveladservices.com", "clientservices.googleapis.com",
  "update.googleapis.com", "dl.google.com", "dl.l.google.com", "mtalk.google.com",
  "alt1-mtalk.google.com", "alt2-mtalk.google.com", "alt3-mtalk.google.com",
  "alt4-mtalk.google.com", "alt5-mtalk.google.com", "alt6-mtalk.google.com",
  "alt7-mtalk.google.com", "alt8-mtalk.google.com", "fairplay.l.qq.com",
  "livew.l.qq.com", "vd.l.qq.com", "vi.l.qq.com", "analytics.strava.com",
  "msg.umeng.com", "msg.umengcloud.com",
  "zj96596.com", "uuremote.com", "day.app", "hzmetro.com", "dtdream.com",
  "msmartlife.com", "maimemo.com", "mubu.com", "95fenapp.com", "xiaocantech.com",
  "realtech-inc.com", "alltuu.com", "baibaoshu.net", "baibaoshu.com", "jdbible.com",
  "dji.com", "djicdn.com", "eufylife.com", "anker.com", "igpsport.com", "usmile.com",
  "api.statsig.com", "statsigapi.net", "featuregates.org", "arkoselabs.com",
  "client-api.arkoselabs.com", "intercom.io", "intercomcdn.com",
  "firebaseinstallations.googleapis.com", "fcm.googleapis.com", "fcmtoken.googleapis.com",
  "safebrowsing.googleapis.com", "csi.gstatic.com", "fonts.gstatic.com", "fonts.gstatic.cn",
  "ts.net",
  "graph.facebook.com", "staticxx.facebook.com", "connect.facebook.net",
  "l.google.com", "googleapis.cn", "gstatic.cn",
  "s.youtube.com", "syndication.twitter.com", "cdn.syndication.twimg.com",
  "heads-fa.spotify.com", "heads-ak.spotify.com.edgesuite.net",
  "crl.microsoft.com", "launch.apple.com"
)
foreach ($ul in (Fetch-Lines "https://raw.githubusercontent.com/ddgksf2013/Filter/master/Unbreak.list")) {
  $trimmed = $ul.Trim()
  if ($trimmed -eq '' -or $trimmed.StartsWith('#')) { continue }
  $parts = $trimmed -split ','
  if ($parts.Count -ge 2 -and ($parts[0].Trim() -match '^(?i)DOMAIN(-SUFFIX)?$')) {
    $whitelist += $parts[1].Trim()
  }
}
$adRaw = @()
$adRaw += Fetch-Lines "https://raw.githubusercontent.com/TG-Twilight/AWAvenue-Ads-Rule/main/Filters/AWAvenue-Ads-Rule-QuantumultX.list"
$adRaw += Fetch-Lines "https://raw.githubusercontent.com/fmz200/wool_scripts/main/QuantumultX/filter/filter.list"
$adRaw += Fetch-Lines "https://raw.githubusercontent.com/zirawell/R-Store/main/Rule/QuanX/Adblock/All/filter/wechatAdBlock.list"
$adRaw += Fetch-Lines "https://raw.githubusercontent.com/zirawell/R-Store/main/Rule/QuanX/Adblock/All/filter/alipayAdBlock.list"
$adRaw += Fetch-Lines "https://raw.githubusercontent.com/zirawell/R-Store/main/Rule/QuanX/Adblock/All/filter/appAdBlock.list"
$adRaw += Fetch-Lines "https://raw.githubusercontent.com/app2smile/rules/master/rule/bilibili-ad-qx.list"
$adRaw += Fetch-Lines "https://raw.githubusercontent.com/app2smile/rules/master/rule/tieba-ad-qx.list"
$adRaw += Fetch-Lines "https://raw.githubusercontent.com/limbopro/Adblock4limbo/main/QuantumultX/rule/Adblock4limbo.list"

$adLocalCustom = @(
  "HOST, msmp.abchina.com.cn, AdBlock",
  "HOST, dns.google, AdBlock",
  "HOST, metric-service.httpdns.aliyuncs.com, AdBlock",
  "IP-CIDR, 203.107.1.0/24, AdBlock",
  "IP-CIDR, 203.119.204.226/32, AdBlock",
  "IP-CIDR, 203.119.238.194/32, AdBlock",
  "IP6-CIDR, 2401:b180:2000::/36, AdBlock",
  "IP6-CIDR, 2401:b180:7001::/48, AdBlock",
  "HOST-SUFFIX, mcdn.bilivideo.cn, AdBlock",
  "HOST-SUFFIX, szbdyd.com, AdBlock",
  "HOST-SUFFIX, pkoplink.com, AdBlock",
  "HOST-SUFFIX, onethingpcs.com, AdBlock",
  "HOST-SUFFIX, xycdn.com, AdBlock",
  "HOST, amap-aos-info-nogw.amap.com, AdBlock",
  "HOST, free-aos-cdn-image.amap.com, AdBlock",
  "HOST-SUFFIX, v.smtcdns.com, AdBlock",
  "HOST, afd.baidu.com, AdBlock",
  "HOST, afdconf.baidu.com, AdBlock",
  "HOST, mobads.baidu.com, AdBlock",
  "HOST, mobads-pre-config.cdn.bcebos.com, AdBlock",
  "HOST, api-v3.mentamob.com, AdBlock",
  "HOST, api-nxs-v4.mentamob.com, AdBlock",
  "HOST, sdk.beizi.biz, AdBlock",
  "HOST, sdktmp.hubcloud.com.cn, AdBlock",
  "HOST, ad-api.adn-plus.com.cn, AdBlock",
  "HOST, sdk.adx.adwangmai.com, AdBlock",
  "HOST, cpc-service-square.iggrowth.cn, AdBlock",
  "HOST, cpc-service-square.58iclick.com, AdBlock",
  "HOST, v2mi.gdt.qq.com, AdBlock",
  "HOST, api-access.pangolin-sdk-toutiao.com, AdBlock",
  "HOST, ms.applovin.com, AdBlock",
  "HOST, ms4.applovin.com, AdBlock",
  "HOST-SUFFIX, fc-video.cdn.bcebos.com, AdBlock",
  "HOST, abapi.hellobike.com, AdBlock",
  "HOST, apmgw.hellobike.com, AdBlock",
  "HOST, cdn.hellobike.com, AdBlock",
  "HOST, ip.hellobike.com, AdBlock",
  "HOST, api.biliapi.com, AdBlock",
  "HOST, app.biliapi.com, AdBlock",
  "HOST, api.biliapi.net, AdBlock",
  "HOST, app.biliapi.net, AdBlock",
  "HOST, stun.chat.bilibili.com, AdBlock",
  "HOST, tracker.chat.bilibili.com, AdBlock",
  "HOST, p2p.chat.bilibili.com, AdBlock",
  "HOST-WILDCARD, *-misc-l*.fqnovel.com, AdBlock",
  "HOST-WILDCARD, *-reading-ad.qznovelvod.com, AdBlock",
  "HOST-WILDCARD, *-ad-sign.byteimg.com, AdBlock",
  "HOST-WILDCARD, *-iosreadingvideo.qznovelvod.com, AdBlock",
  "HOST-WILDCARD, ads*-normal-l*.zijieapi.com, AdBlock",
  "HOST-SUFFIX, v11-reading-video.qznovelvod.com, AdBlock",
  "HOST-SUFFIX, v11-cold1.douyinvod.com, AdBlock",
  "HOST-SUFFIX, domop.com, AdBlock",
  "HOST-SUFFIX, ad-dr.com, AdBlock",
  "HOST, sdk-open-ad.talk-plus.com, AdBlock",
  "HOST-SUFFIX, vartrack.com, AdBlock",
  "HOST, loadstart.logg.aerogx.com, AdBlock",
  "HOST, m-stat.m.shopee.tw, AdBlock",
  "HOST, shopee-tracker-sign-in.shopeemobile.com, AdBlock",
  "HOST-SUFFIX, shujupie.com, AdBlock",
  "HOST-SUFFIX, statisticslinks.com, AdBlock",
  "HOST, yumao.puata.info, AdBlock",
  "HOST-SUFFIX, gepush.com, AdBlock",
  "HOST-SUFFIX, getui.com, AdBlock",
  "HOST-SUFFIX, getui.net, AdBlock",
  "HOST-SUFFIX, outbrain.com, AdBlock",
  "HOST-SUFFIX, outbrainimg.com, AdBlock",
  "HOST-SUFFIX, pubmatic.com, AdBlock",
  "HOST-SUFFIX, openx.net, AdBlock",
  "HOST-SUFFIX, bidswitch.net, AdBlock",
  "HOST-SUFFIX, casalemedia.com, AdBlock",
  "HOST-SUFFIX, adnx.com, AdBlock",
  "HOST-SUFFIX, media.net, AdBlock",
  "HOST-SUFFIX, adform.net, AdBlock",
  "HOST-SUFFIX, seedtag.com, AdBlock",
  "HOST-SUFFIX, tremorhub.com, AdBlock",
  "HOST-SUFFIX, monetixads.com, AdBlock",
  "HOST-SUFFIX, nexx360.io, AdBlock",
  "HOST-SUFFIX, servenobid.com, AdBlock",
  "HOST-SUFFIX, cootlogix.com, AdBlock",
  "HOST-SUFFIX, kueezrtb.com, AdBlock",
  "HOST-SUFFIX, adrubi.com, AdBlock",
  "HOST-SUFFIX, adtarget.biz, AdBlock",
  "HOST-SUFFIX, omni-dex.io, AdBlock",
  "HOST-SUFFIX, 4dex.io, AdBlock",
  "HOST-SUFFIX, rfihub.com, AdBlock",
  "HOST-SUFFIX, rfihub.net, AdBlock",
  "HOST-SUFFIX, scorecardresearch.com, AdBlock",
  "HOST-SUFFIX, eyeota.net, AdBlock",
  "HOST-SUFFIX, demdex.net, AdBlock",
  "HOST-SUFFIX, imrworldwide.com, AdBlock",
  "HOST-SUFFIX, liadm.com, AdBlock",
  "HOST-SUFFIX, everesttech.net, AdBlock",
  "HOST-SUFFIX, rezync.com, AdBlock",
  "HOST-SUFFIX, holmesmind.com, AdBlock",
  "HOST-SUFFIX, rbstsystems.live, AdBlock",
  "HOST-SUFFIX, rtmark.net, AdBlock",
  "HOST-SUFFIX, sootoarathus.net, AdBlock",
  "HOST-SUFFIX, chagnougoalry.net, AdBlock",
  "HOST-SUFFIX, brilliantchap.com, AdBlock",
  "HOST-SUFFIX, aqle3.com, AdBlock",
  "HOST, hd.xiaojukeji.com, AdBlock",
  "HOST, gwp.xiaojukeji.com, AdBlock",
  "HOST, titan.pinduoduo.com, AdBlock",
  "HOST, xg.pinduoduo.com, AdBlock",
  "HOST, cdl-1.pddpic.com, AdBlock",
  "HOST, cdl-p2.pddpic.com, AdBlock",
  "HOST, cd-1.pddpic.com, AdBlock",
  "HOST, apm.pinduoduo.com, AdBlock",
  "HOST, th-b.pinduoduo.com, AdBlock",
  "HOST, ta.pinduoduo.com, AdBlock",
  "HOST, th.pinduoduo.com, AdBlock",
  "HOST, th-a.pinduoduo.com, AdBlock",
  "HOST, ta-a.pinduoduo.com, AdBlock",
  "HOST, meta.pinduoduo.com, AdBlock",
  "HOST, apm-a.pinduoduo.com, AdBlock",
  "HOST-SUFFIX, apmplus.volces.com, AdBlock",
  "HOST-SUFFIX, gator.volces.com, AdBlock",
  "HOST, api.share.mob.com, AdBlock",
  "HOST, cfgc.zztfly.com, AdBlock",
  "HOST, upc.zztfly.com, AdBlock",
  "HOST, fdl.zztfly.com, AdBlock",
  "HOST, errc.zztfly.com, AdBlock",
  "HOST, devc.zztfly.com, AdBlock",
  "HOST, log-auth.zztfly.com, AdBlock",
  "HOST, api-auth.zztfly.com, AdBlock",
  "HOST, cdn-api-auth.zztfly.com, AdBlock",
  "HOST-SUFFIX, flysleep.cn, AdBlock",
  "HOST, t-ads.xiaohongshu.com, AdBlock",
  "HOST, aet.spotify.com, AdBlock",
  "HOST, adashx.m.taobao.com, AdBlock",
  "HOST, ossgw.alicdn.com, AdBlock",
  "HOST, ems.youku.com, AdBlock",
  "HOST, hudong.alicdn.com, AdBlock",
  "HOST, h-adashx.ut.taobao.com, AdBlock",
  "HOST, ut.taobao.com, AdBlock",
  "HOST, ad-api.4pyun.com, AdBlock",
  "HOST, ad-files.4pyun.com, AdBlock",
  "HOST, ad.maoyan.com, AdBlock",
  "HOST, ads-shopping.shouqianba.com, AdBlock",
  "HOST, ads.ishansong.com, AdBlock",
  "HOST, api.hongyibo.com.cn, AdBlock",
  "HOST, api.zysdsk.cn, AdBlock",
  "HOST, bigdata-behaviordata.189.cn, AdBlock",
  "HOST, djad.nmgyhxxkj.cn, AdBlock",
  "HOST, dsp.fcbox.com, AdBlock",
  "HOST, et.ykccn.com, AdBlock",
  "HOST, file.dian.so, AdBlock",
  "HOST, logs-bigdata.yeehaw.com.cn, AdBlock",
  "HOST, pro.dajuhl.com, AdBlock",
  "HOST, rumt-zh.com, AdBlock",
  "HOST, smarket.dian.so, AdBlock",
  "HOST, tracker-prd.aldi.com.cn, AdBlock",
  "HOST-SUFFIX, ad.duoduo.link, AdBlock",
  "HOST-SUFFIX, wxsmsdy.video.qq.com, AdBlock",
  "HOST-SUFFIX, iyes.youku.com, AdBlock",
  "HOST-SUFFIX, jzt.jd.com, AdBlock",
  "HOST-SUFFIX, img-x.jd.com, AdBlock",
  "HOST-SUFFIX, du.jd.com, AdBlock",
  "HOST-SUFFIX, c-nfa.jd.com, AdBlock",
  "HOST-SUFFIX, cm.jd.com, AdBlock",
  "HOST-SUFFIX, jddebug.com, AdBlock",
  "HOST-SUFFIX, policy.jd.com, AdBlock",
  "HOST-SUFFIX, kepler.jd.com, AdBlock",
  "HOST-SUFFIX, bdsp.x.jd.com, AdBlock",
  "HOST-SUFFIX, bdsp-x.jd.com, AdBlock",
  "HOST-SUFFIX, dsp-x.jd.com, AdBlock",
  "HOST-SUFFIX, keplerapi.jd.com, AdBlock",
  "HOST-SUFFIX, ad.3.cn, AdBlock",
  "HOST-SUFFIX, jd.c-ptsp.com.cn, AdBlock",
  "HOST, dns.jd.com, AdBlock",
  "IP-CIDR, 101.124.19.122/32, AdBlock",
  "HOST, ma-adx.ctrip.com, AdBlock",
  "HOST-SUFFIX, cupid.iqiyi.com, AdBlock",
  "HOST, t7z.cupid.iqiyi.com, AdBlock",
  "HOST, t7z.cupid.ptqy.gitv.tv, AdBlock",
  "HOST-SUFFIX, ad.m.iqiyi.com, AdBlock",
  "HOST-SUFFIX, afp.iqiyi.com, AdBlock",
  "HOST-SUFFIX, api.cupid.iqiyi.com, AdBlock",
  "HOST-SUFFIX, api.cupid.qiyi.com, AdBlock",
  "HOST-SUFFIX, cloudpush.iqiyi.com, AdBlock",
  "HOST-SUFFIX, gamecenter.iqiyi.com, AdBlock",
  "HOST-SUFFIX, mbdlog.iqiyi.com, AdBlock",
  "HOST-SUFFIX, msg.iqiyi.com, AdBlock",
  "HOST-SUFFIX, msg.video.qiyi.com, AdBlock",
  "HOST-SUFFIX, msg2.video.qiyi.com, AdBlock",
  "HOST, iqiyim.adtrack.enlightent.cn, AdBlock",
  "HOST, ef-dongfeng.tanx.com, AdBlock",
  "HOST-SUFFIX, da.mgtv.com, AdBlock",
  "HOST-SUFFIX, cmop.mgtv.com, AdBlock",
  "HOST, dflow.bz.mgtv.com, AdBlock",
  "HOST, encounter.bz.mgtv.com, AdBlock",
  "HOST, floor.bz.mgtv.com, AdBlock",
  "HOST, layer.bz.mgtv.com, AdBlock",
  "HOST, mob.bz.mgtv.com, AdBlock",
  "HOST, rc-topic-api.bz.mgtv.com, AdBlock",
  "HOST, vip.bz.mgtv.com, AdBlock",
  "HOST-SUFFIX, exoclick.com, AdBlock",
  "HOST-SUFFIX, exosrv.com, AdBlock",
  "HOST-SUFFIX, magsrv.com, AdBlock",
  "HOST-SUFFIX, pemsrv.com, AdBlock",
  "HOST-SUFFIX, realsrv.com, AdBlock",
  "HOST-SUFFIX, tsyndicate.com, AdBlock",
  "HOST-SUFFIX, trafficstars.com, AdBlock",
  "HOST-SUFFIX, juicyads.com, AdBlock",
  "HOST-SUFFIX, juicyads.in, AdBlock",
  "HOST-SUFFIX, jads.co, AdBlock",
  "HOST-SUFFIX, mnaspm.com, AdBlock",
  "HOST-SUFFIX, capndr.com, AdBlock",
  "HOST-SUFFIX, wpadmngr.com, AdBlock",
  "HOST-SUFFIX, wpshsdk.com, AdBlock",
  "HOST-SUFFIX, wpushsdk.com, AdBlock",
  "HOST-SUFFIX, vntsm.com, AdBlock",
  "HOST-SUFFIX, ad-nex.com, AdBlock",
  "HOST-SUFFIX, waqool.com, AdBlock",
  "HOST-SUFFIX, popads.net, AdBlock",
  "HOST-SUFFIX, popcash.net, AdBlock",
  "HOST-SUFFIX, trafficjunky.net, AdBlock",
  "HOST-SUFFIX, trafficjunky.com, AdBlock",
  "HOST-SUFFIX, trafficfactory.biz, AdBlock",
  "HOST-SUFFIX, clickadu.com, AdBlock",
  "HOST-SUFFIX, clckadu.com, AdBlock",
  "HOST-SUFFIX, clickaine.com, AdBlock",
  "HOST-SUFFIX, propellerads.com, AdBlock",
  "HOST-SUFFIX, adspyglass.com, AdBlock",
  "HOST-SUFFIX, asg.vidcdn.net, AdBlock",
  "HOST-SUFFIX, hilltopads.net, AdBlock",
  "HOST-SUFFIX, hilltopads.com, AdBlock",
  "HOST-SUFFIX, eroadvertising.com, AdBlock",
  "HOST-SUFFIX, ero-advertising.com, AdBlock",
  "HOST-SUFFIX, plugrush.com, AdBlock",
  "HOST-SUFFIX, adxpansion.com, AdBlock",
  "HOST-SUFFIX, xlivrdr.com, AdBlock",
  "HOST-SUFFIX, xlviirdr.com, AdBlock",
  "HOST-SUFFIX, myavlive.com, AdBlock",
  "HOST-SUFFIX, rmhfrtnd.com, AdBlock",
  "HOST-SUFFIX, adxadserv.com, AdBlock",
  "HOST-SUFFIX, rtmark.net, AdBlock",
  "HOST-SUFFIX, holmesmind.com, AdBlock",
  "HOST-SUFFIX, adsterra.com, AdBlock",
  "HOST-SUFFIX, highperformanceformat.com, AdBlock",
  "HOST-SUFFIX, profitablecpmrate.com, AdBlock",
  "HOST-SUFFIX, bngpt.com, AdBlock",
  "HOST-SUFFIX, bcprm.com, AdBlock",
  "HOST-SUFFIX, taboola.com, AdBlock",
  "HOST-SUFFIX, taboolasyndication.com, AdBlock",
  "HOST-SUFFIX, criteo.com, AdBlock",
  "HOST-SUFFIX, criteo.net, AdBlock",
  "HOST-SUFFIX, amazon-adsystem.com, AdBlock",
  "HOST-SUFFIX, adnxs.com, AdBlock",
  "HOST-SUFFIX, adsrvr.org, AdBlock",
  "HOST-SUFFIX, rubiconproject.com, AdBlock",
  "HOST-SUFFIX, smartadserver.com, AdBlock",
  "HOST-SUFFIX, moatads.com, AdBlock",
  "HOST-SUFFIX, teads.tv, AdBlock",
  "HOST-SUFFIX, indexww.com, AdBlock",
  "HOST-SUFFIX, 3lift.com, AdBlock",
  "HOST-SUFFIX, sharethrough.com, AdBlock",
  "HOST-SUFFIX, gumgum.com, AdBlock",
  "HOST-SUFFIX, quantserve.com, AdBlock",
  "HOST-SUFFIX, quantcount.com, AdBlock",
  "HOST-SUFFIX, chartbeat.com, AdBlock",
  "HOST-SUFFIX, chartbeat.net, AdBlock",
  "HOST-SUFFIX, mgid.com, AdBlock",
  "HOST-SUFFIX, revcontent.com, AdBlock",
  "HOST-SUFFIX, adroll.com, AdBlock",
  "HOST-SUFFIX, applovin.com, AdBlock",
  "HOST-SUFFIX, applvn.com, AdBlock",
  "HOST-SUFFIX, vungle.com, AdBlock",
  "HOST-SUFFIX, chartboost.com, AdBlock",
  "HOST-SUFFIX, ironsrc.com, AdBlock",
  "HOST-SUFFIX, unityads.unity3d.com, AdBlock",
  "HOST-SUFFIX, ads.x.com, AdBlock",
  "HOST-SUFFIX, ads-api.x.com, AdBlock",
  "HOST-SUFFIX, analytics.x.com, AdBlock",
  "HOST-SUFFIX, ads.tiktok.com, AdBlock",
  "HOST-SUFFIX, ads-api.tiktok.com, AdBlock",
  "HOST-SUFFIX, ads-sg.tiktok.com, AdBlock",
  "HOST-SUFFIX, ads-us.tiktok.com, AdBlock",
  "HOST-SUFFIX, analytics-sg.tiktok.com, AdBlock",
  "HOST-SUFFIX, log.byteoversea.com, AdBlock",
  "HOST-SUFFIX, mon.byteoversea.com, AdBlock",
  "HOST-SUFFIX, rtlog.byteoversea.com, AdBlock",
  "HOST-SUFFIX, ads.reddit.com, AdBlock",
  "HOST-SUFFIX, d.reddit.com, AdBlock",
  "HOST-SUFFIX, w3-reporting.reddit.com, AdBlock",
  "HOST-SUFFIX, ads.pinterest.com, AdBlock",
  "HOST-SUFFIX, trk.pinterest.com, AdBlock",
  "HOST-SUFFIX, ct.pinterest.com, AdBlock",
  "HOST-SUFFIX, gliacloud.com, AdBlock"
)
$adRules = ConvertTo-QxRules ($adLocalCustom + $adRaw) "AdBlock" $whitelist
Write-RuleFile "rules/AdBlock.list" "# Merged AdBlock + PCDN + HTTPDNS (personal whitelist excluded)" $adRules $whitelist

# Direct_Apps.list (Synology + SteamCN + BiliBili + ChinaMedia + installed CN apps)
$directAppsRaw = @()
$directAppsRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Synology/Synology.list"
$directAppsRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/SteamCN/SteamCN.list"
$directAppsRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/BiliBili/BiliBili.list"
$directAppsRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/ChinaMedia/ChinaMedia.list"
$directAppsCustom = @(
  "HOST-SUFFIX, moonshot.cn, direct",
  "HOST-SUFFIX, icbc.com.cn, direct",
  "HOST-SUFFIX, mybank.cn, direct",
  "HOST-SUFFIX, 95516.com, direct",
  "HOST-SUFFIX, unionpay.com, direct",
  "HOST-SUFFIX, zjrcu.com, direct",
  "HOST-SUFFIX, 12306.cn, direct",
  "HOST-SUFFIX, zjzwfw.gov.cn, direct",
  "HOST-SUFFIX, 122.gov.cn, direct",
  "HOST-SUFFIX, chsi.com.cn, direct",
  "HOST-SUFFIX, todesk.com, direct",
  "HOST-SUFFIX, oray.com, direct",
  "HOST-SUFFIX, oray.net, direct",
  "HOST-SUFFIX, bambulab.cn, direct",
  "HOST-SUFFIX, bambulab.com, direct",
  "HOST-SUFFIX, jlc.com, direct",
  "HOST-SUFFIX, szlcsc.com, direct",
  "HOST-SUFFIX, midea.com, direct",
  "HOST-SUFFIX, ruijie.com.cn, direct",
  "HOST-SUFFIX, heytap.com, direct",
  "HOST-SUFFIX, 5eplay.com, direct",
  "HOST-SUFFIX, pwesports.cn, direct",
  "HOST-SUFFIX, youpin898.com, direct",
  "HOST-SUFFIX, quark.cn, direct",
  "HOST-SUFFIX, xunlei.com, direct",
  "HOST-SUFFIX, dingtalk.com, direct",
  "HOST-SUFFIX, wps.cn, direct",
  "HOST-SUFFIX, chaoxing.com, direct",
  "HOST-SUFFIX, zhihuishu.com, direct",
  "HOST-SUFFIX, zerotier.com, direct",
  "HOST-SUFFIX, rustdesk.com, direct",
  "HOST-SUFFIX, zj96596.com, direct",
  "HOST-SUFFIX, uuremote.com, direct",
  "HOST-SUFFIX, day.app, direct",
  "HOST-SUFFIX, hzmetro.com, direct",
  "HOST-SUFFIX, dtdream.com, direct",
  "HOST-SUFFIX, mi.com, direct",
  "HOST-SUFFIX, xiaomi.com, direct",
  "HOST-SUFFIX, xiaomi.net, direct",
  "HOST-SUFFIX, mi-img.com, direct",
  "HOST-SUFFIX, miot-spec.org, direct",
  "HOST-SUFFIX, msmartlife.com, direct",
  "HOST-SUFFIX, dji.com, direct",
  "HOST-SUFFIX, djicdn.com, direct",
  "HOST-SUFFIX, skypixel.com, direct",
  "HOST-SUFFIX, eufylife.com, direct",
  "HOST-SUFFIX, anker.com, direct",
  "HOST-SUFFIX, usmile.com, direct",
  "HOST-SUFFIX, tailg.com.cn, direct",
  "HOST-SUFFIX, igpsport.com, direct",
  "HOST-SUFFIX, maimemo.com, direct",
  "HOST-SUFFIX, mubu.com, direct",
  "HOST-SUFFIX, xiaoe-tech.com, direct",
  "HOST-SUFFIX, xiaoeknow.com, direct",
  "HOST-SUFFIX, wakeup.fun, direct",
  "HOST-SUFFIX, alltuu.com, direct",
  "HOST-SUFFIX, 95fenapp.com, direct",
  "HOST-SUFFIX, xiaocantech.com, direct",
  "HOST-SUFFIX, realtech-inc.com, direct",
  "HOST-SUFFIX, baibaoshu.net, direct",
  "HOST-SUFFIX, baibaoshu.com, direct",
  "HOST-SUFFIX, jdbible.com, direct",
  "HOST-SUFFIX, alipay.com, direct",
  "HOST-SUFFIX, alipayobjects.com, direct",
  "HOST-SUFFIX, alipaydns.com, direct",
  "HOST-SUFFIX, antgroup.com, direct",
  "HOST-SUFFIX, antfin.com, direct",
  "HOST-SUFFIX, alipays.com, direct",
  "HOST, ad.12306.cn, direct",
  "HOST, sdkapp.uve.weibo.com, direct",
  "HOST-SUFFIX, push.apple.com, direct",
  "HOST, appleid.apple.com, direct",
  "HOST-SUFFIX, ts.net, direct",
  "HOST-SUFFIX, snssdk.com, direct",
  "HOST-SUFFIX, ipstatp.com, direct",
  "IP-CIDR, 100.64.0.0/10, direct"
)
$directAppsRules = ConvertTo-QxRules ($directAppsCustom + $directAppsRaw) "direct" @("steamusercontent.com")
Write-RuleFile "rules/Direct_Apps.list" "# Direct Apps (Synology / SteamCN / BiliBili / ChinaMedia / Kimi / CN Banks & Tools)" $directAppsRules

# HK.list (HK Banks, Payment, Telecom & Transit)
$hkCustom = @(
  "HOST-SUFFIX, hsbc.com.hk, HKService",
  "HOST-SUFFIX, hsbc.com, HKService",
  "HOST-SUFFIX, hsbcnet.com, HKService",
  "HOST-SUFFIX, bochk.com, HKService",
  "HOST-SUFFIX, za.group, HKService",
  "HOST-SUFFIX, zabank.com, HKService",
  "HOST-SUFFIX, alipayhk.com, HKService",
  "HOST-SUFFIX, alipay.hk, HKService",
  "HOST-SUFFIX, octopus.com.hk, HKService",
  "HOST-SUFFIX, octopuscards.com, HKService",
  "HOST-SUFFIX, clubsim.com.hk, HKService",
  "HOST-SUFFIX, cslmobile.com, HKService",
  "HOST-SUFFIX, hkcsl.com, HKService",
  "HOST-SUFFIX, theclub.com.hk, HKService",
  "HOST-SUFFIX, pccw.com, HKService",
  "HOST-SUFFIX, mtr.com.hk, HKService",
  "HOST-SUFFIX, gov.hk, HKService"
)
$hkRules = ConvertTo-QxRules $hkCustom "HKService"
Write-RuleFile "rules/HK.list" "# Hong Kong Banks, Wallet, Telecom & Transit (HSBC / BOCHK / ZA / AlipayHK / Octopus / Club Sim / MTR)" $hkRules

# Finance.list (Global Payment + Web3 Crypto)
$financeRaw = @()
$financeRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/PayPal/PayPal.list"
$financeRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Crypto/Crypto.list"
$financeCustom = @(
  "HOST-SUFFIX, wise.com, Finance",
  "HOST-SUFFIX, transferwise.com, Finance",
  "HOST-SUFFIX, firsty.app, Finance",
  "HOST-SUFFIX, firsty.com, Finance",
  "HOST-SUFFIX, stripe.com, Finance",
  "HOST-SUFFIX, stripecdn.com, Finance",
  "HOST-SUFFIX, metamask.io, Finance",
  "HOST-SUFFIX, consensys.io, Finance",
  "HOST-SUFFIX, codefi.network, Finance",
  "HOST-SUFFIX, infura.io, Finance",
  "HOST-SUFFIX, alchemy.com, Finance",
  "HOST-SUFFIX, alchemyapi.io, Finance",
  "HOST-SUFFIX, quiknode.pro, Finance",
  "HOST-SUFFIX, ankr.com, Finance",
  "HOST-SUFFIX, llamarpc.com, Finance",
  "HOST-SUFFIX, publicnode.com, Finance",
  "HOST-SUFFIX, drpc.org, Finance",
  "HOST-SUFFIX, walletconnect.com, Finance",
  "HOST-SUFFIX, walletconnect.org, Finance",
  "HOST-SUFFIX, reown.com, Finance",
  "HOST-SUFFIX, etherscan.io, Finance",
  "HOST-SUFFIX, bscscan.com, Finance",
  "HOST-SUFFIX, polygonscan.com, Finance",
  "HOST-SUFFIX, arbiscan.io, Finance",
  "HOST-SUFFIX, basescan.org, Finance",
  "HOST-SUFFIX, solscan.io, Finance",
  "HOST-SUFFIX, uniswap.org, Finance",
  "HOST-SUFFIX, coingecko.com, Finance",
  "HOST-SUFFIX, coinmarketcap.com, Finance",
  "HOST-SUFFIX, defillama.com, Finance",
  "HOST-SUFFIX, debank.com, Finance",
  "HOST-SUFFIX, opensea.io, Finance"
)
$financeRules = ConvertTo-QxRules ($financeCustom + $financeRaw) "Finance"
Write-RuleFile "rules/Finance.list" "# Global Finance, Payment & Web3 Crypto (PayPal / Wise / MetaMask / RPCs / Stripe)" $financeRules

# Social.list (Twitter/X + Instagram + Threads + Facebook + WhatsApp + ProtonMail + Zoom + Strava + Keybase + Delta Chat)
$socialRaw = @()
$socialRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Twitter/Twitter.list"
$socialRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Instagram/Instagram.list"
$socialRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Facebook/Facebook.list"
$socialRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Whatsapp/Whatsapp.list"
$socialRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Protonmail/Protonmail.list"
$socialCustom = @(
  "HOST-SUFFIX, threads.com, Social",
  "HOST-SUFFIX, threads.net, Social",
  "HOST-SUFFIX, proton.me, Social",
  "HOST-SUFFIX, pm.me, Social",
  "HOST-SUFFIX, zoom.us, Social",
  "HOST-SUFFIX, zoom.com, Social",
  "HOST-SUFFIX, zoomgov.com, Social",
  "HOST-SUFFIX, strava.com, Social",
  "HOST-SUFFIX, keybase.io, Social",
  "HOST-SUFFIX, keybaseapi.com, Social",
  "HOST-SUFFIX, delta.chat, Social",
  "HOST-SUFFIX, tatotalk.com, Social",
  "HOST-SUFFIX, swim.com, Social",
  "HOST-SUFFIX, spiraledge.com, Social",
  "HOST-SUFFIX, opengym.app, Social",
  "HOST-SUFFIX, peakwatch.co, Social",
  "HOST-SUFFIX, mimi.io, Social",
  "HOST-SUFFIX, x.com, Social",
  "HOST-SUFFIX, twimg.com, Social",
  "HOST-SUFFIX, t.co, Social",
  "HOST-SUFFIX, cdninstagram.com, Social",
  "HOST-SUFFIX, ig.me, Social",
  "HOST-SUFFIX, fbcdn.net, Social",
  "HOST-SUFFIX, fbsbx.com, Social",
  "HOST-SUFFIX, wa.me, Social",
  "HOST-SUFFIX, reddit.com, Social",
  "HOST-SUFFIX, redd.it, Social",
  "HOST-SUFFIX, redditmedia.com, Social",
  "HOST-SUFFIX, redditstatic.com, Social",
  "HOST-SUFFIX, redditinc.com, Social",
  "HOST-SUFFIX, discord.com, Social",
  "HOST-SUFFIX, discordapp.com, Social",
  "HOST-SUFFIX, discordapp.net, Social",
  "HOST-SUFFIX, discord.gg, Social",
  "HOST-SUFFIX, discord.media, Social",
  "HOST-SUFFIX, discordcdn.com, Social",
  "HOST-SUFFIX, pinterest.com, Social",
  "HOST-SUFFIX, pinimg.com, Social",
  "HOST-SUFFIX, pin.it, Social",
  "HOST-SUFFIX, pixiv.net, Social",
  "HOST-SUFFIX, pximg.net, Social",
  "HOST-SUFFIX, fanbox.cc, Social",
  "HOST-SUFFIX, twitch.tv, Social",
  "HOST-SUFFIX, ttvnw.net, Social",
  "HOST-SUFFIX, jtvnw.net, Social",
  "HOST-SUFFIX, medium.com, Social",
  "HOST-SUFFIX, substack.com, Social",
  "HOST-SUFFIX, substackcdn.com, Social",
  "HOST-SUFFIX, quora.com, Social",
  "HOST-SUFFIX, quoracdn.net, Social",
  "HOST-SUFFIX, producthunt.com, Social",
  "HOST-SUFFIX, ycombinator.com, Social",
  "HOST-SUFFIX, tumblr.com, Social",
  "HOST-SUFFIX, disqus.com, Social",
  "HOST-SUFFIX, disquscdn.com, Social"
)
$socialRules = ConvertTo-QxRules ($socialCustom + $socialRaw) "Social"
Write-RuleFile "rules/Social.list" "# Overseas Social & Messaging (X / Instagram / Threads / Facebook / WhatsApp / ProtonMail / Zoom)" $socialRules

# AppStore.list (Overseas App Store / Apple Music Classical / TestFlight / Developer)
$appStoreRaw = @()
$appStoreRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/AppStore/AppStore.list"
$appStoreRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/AppleMusic/AppleMusic.list"
$appStoreRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/TestFlight/TestFlight.list"
$appStoreCustom = @(
  "HOST, apps.apple.com, AppStore",
  "HOST, itunes.apple.com, AppStore",
  "HOST, amp-api-search-edge.apps.apple.com, AppStore",
  "HOST, amp-api-updates.apps.apple.com, AppStore",
  "HOST, amp-api.apps.apple.com, AppStore",
  "HOST, amp-api.media.apple.com, AppStore",
  "HOST, amp-api.music.apple.com, AppStore",
  "HOST, api-edge.apps.apple.com, AppStore",
  "HOST, api.apps.apple.com, AppStore",
  "HOST, play.itunes.apple.com, AppStore",
  "HOST, beta.itunes.apple.com, AppStore",
  "HOST, lookup-api.apple.com, AppStore",
  "HOST-SUFFIX, classical.music.apple.com, AppStore",
  "HOST, developer.apple.com, AppStore"
)
$appStoreRules = ConvertTo-QxRules ($appStoreCustom + $appStoreRaw) "AppStore"
Write-RuleFile "rules/AppStore.list" "# Overseas App Store, TestFlight, Apple Music Classical & Developer" $appStoreRules

# DevTools.list (GitHub + Adobe + Obsidian + Termius + Brave + Bible + Media Scrapers)
$devRaw = @()
$devRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/GitHub/GitHub.list"
$devRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Adobe/Adobe.list"
$devCustom = @(
  "HOST-SUFFIX, obsidian.md, GitHub",
  "HOST-SUFFIX, termius.com, GitHub",
  "HOST-SUFFIX, tailscale.com, GitHub",
  "HOST-SUFFIX, tailscale.io, GitHub",
  "HOST-SUFFIX, brave.com, GitHub",
  "HOST-SUFFIX, bravesoftware.com, GitHub",
  "HOST-SUFFIX, scripting.app, GitHub",
  "HOST-SUFFIX, firecore.com, GitHub",
  "HOST-SUFFIX, e-sword.net, GitHub",
  "HOST-SUFFIX, bible.com, GitHub",
  "HOST-SUFFIX, youversion.com, GitHub",
  "HOST-SUFFIX, wedevote.com, GitHub",
  "HOST-SUFFIX, wd.bible, GitHub",
  "HOST-SUFFIX, wdbook.com, GitHub",
  "HOST-SUFFIX, wdbible.com, GitHub",
  "HOST-SUFFIX, weibible.com, GitHub",
  "USER-AGENT, *WeDevote*, GitHub",
  "HOST-SUFFIX, youversionapi.com, GitHub",
  "HOST-SUFFIX, fuyin.tv, GitHub",
  "HOST-SUFFIX, themoviedb.org, GitHub",
  "HOST-SUFFIX, tmdb.org, GitHub",
  "HOST-SUFFIX, thetvdb.com, GitHub",
  "HOST-SUFFIX, fanart.tv, GitHub",
  "HOST-SUFFIX, opensubtitles.org, GitHub",
  "HOST-SUFFIX, trakt.tv, GitHub",
  "HOST-SUFFIX, blackmagicdesign.com, GitHub",
  "HOST-SUFFIX, sony.net, GitHub",
  "HOST-SUFFIX, jsdelivr.net, GitHub",
  "HOST-SUFFIX, unpkg.com, GitHub",
  "HOST-SUFFIX, cdnjs.cloudflare.com, GitHub",
  "HOST-SUFFIX, esm.sh, GitHub",
  "HOST-SUFFIX, gitlab.com, GitHub",
  "HOST-SUFFIX, gitlab-static.net, GitHub",
  "HOST-SUFFIX, bitbucket.org, GitHub",
  "HOST-SUFFIX, sourceforge.net, GitHub",
  "HOST-SUFFIX, codeberg.org, GitHub",
  "HOST-SUFFIX, yarnpkg.com, GitHub",
  "HOST-SUFFIX, pnpm.io, GitHub",
  "HOST-SUFFIX, pypi.org, GitHub",
  "HOST-SUFFIX, pythonhosted.org, GitHub",
  "HOST-SUFFIX, crates.io, GitHub",
  "HOST-SUFFIX, rust-lang.org, GitHub",
  "HOST-SUFFIX, golang.org, GitHub",
  "HOST-SUFFIX, pkg.go.dev, GitHub",
  "HOST-SUFFIX, docker.com, GitHub",
  "HOST-SUFFIX, docker.io, GitHub",
  "HOST-SUFFIX, quay.io, GitHub",
  "HOST-SUFFIX, k8s.io, GitHub",
  "HOST-SUFFIX, brew.sh, GitHub",
  "HOST-SUFFIX, stackoverflow.com, GitHub",
  "HOST-SUFFIX, sstatic.net, GitHub",
  "HOST-SUFFIX, stackexchange.com, GitHub",
  "HOST-SUFFIX, askubuntu.com, GitHub",
  "HOST-SUFFIX, superuser.com, GitHub",
  "HOST-SUFFIX, serverfault.com, GitHub",
  "HOST-SUFFIX, developer.mozilla.org, GitHub",
  "HOST-SUFFIX, mdn.mozilla.net, GitHub",
  "HOST-SUFFIX, vercel.com, GitHub",
  "HOST-SUFFIX, vercel.app, GitHub",
  "HOST-SUFFIX, netlify.com, GitHub",
  "HOST-SUFFIX, netlify.app, GitHub",
  "HOST-SUFFIX, pages.dev, GitHub",
  "HOST-SUFFIX, workers.dev, GitHub",
  "HOST-SUFFIX, r2.dev, GitHub",
  "HOST-SUFFIX, supabase.com, GitHub",
  "HOST-SUFFIX, supabase.co, GitHub",
  "HOST-SUFFIX, railway.app, GitHub",
  "HOST-SUFFIX, render.com, GitHub",
  "HOST-SUFFIX, fly.io, GitHub",
  "HOST-SUFFIX, figma.com, GitHub",
  "HOST-SUFFIX, notion.so, GitHub",
  "HOST-SUFFIX, notion.site, GitHub",
  "HOST-SUFFIX, notion-static.com, GitHub",
  "HOST-SUFFIX, linear.app, GitHub",
  "HOST-SUFFIX, raycast.com, GitHub",
  "HOST-SUFFIX, search.brave.com, GitHub",
  "HOST-SUFFIX, brave.software, GitHub",
  "HOST-SUFFIX, okaapps.com, GitHub",
  "HOST-SUFFIX, opensubtitles.com, GitHub",
  "HOST-SUFFIX, imdb.com, GitHub",
  "HOST-SUFFIX, m.media-amazon.com, GitHub",
  "HOST-SUFFIX, videolan.org, GitHub",
  "HOST-SUFFIX, wikipedia.org, GitHub",
  "HOST-SUFFIX, wikimedia.org, GitHub",
  "HOST-SUFFIX, wiktionary.org, GitHub",
  "HOST-SUFFIX, wikidata.org, GitHub",
  "HOST-SUFFIX, mediawiki.org, GitHub",
  "HOST-SUFFIX, archive.org, GitHub",
  "HOST-SUFFIX, duckduckgo.com, GitHub"
)
$devRules = ConvertTo-QxRules ($devCustom + $devRaw) "GitHub"
Write-RuleFile "rules/DevTools.list" "# Overseas Dev, GitHub, Productivity, Bible & Media Scrapers" $devRules
Write-Host "`nAll upstream assets synced successfully."
