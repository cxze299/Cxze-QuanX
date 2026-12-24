#!/usr/bin/env pwsh
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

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
  } catch {
    if (Test-Path $dest) {
      Write-Warning "[WARN] Skip updating $relPath (keep existing local copy): $($_.Exception.Message)"
    } else {
      throw "Failed initial download $url -> $relPath : $($_.Exception.Message)"
    }
  }
}

function Fetch-Lines([string]$url) {
  try {
    $content = (Invoke-WebRequest -Uri $url -UseBasicParsing -TimeoutSec 25).Content
    return ($content -split "`r?`n")
  } catch {
    Write-Warning "[WARN] Failed to fetch $url : $($_.Exception.Message)"
    return @()
  }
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

    $formatted = "$qxType, $val, $policyName"
    if ($seen.Add($formatted)) {
      $out.Add($formatted)
    }
  }
  return $out
}

function Write-RuleFile([string]$relPath, [string]$header, [string[]]$rules) {
  $dest = Join-Path $repoRoot $relPath
  if ($rules.Count -eq 0 -and (Test-Path $dest)) {
    Write-Warning "[WARN] 0 rules merged for $relPath, keeping existing file."
    return
  }
  $text = ($header.TrimEnd() + "`n" + ($rules -join "`n") + "`n")
  [System.IO.File]::WriteAllText($dest, $text, $utf8NoBom)
  Write-Host "[RULE] $relPath -> $($rules.Count) rules"
}

# 1. Sync Koolson/Qure icons
$icons = @(
  "Global.png", "Proxy.png", "Available.png", "Bot.png", "Auto.png",
  "Singapore.png", "United_States.png", "Hong_Kong.png", "Japan.png", "World_Map.png",
  "YouTube.png", "ChatGPT.png", "TikTok.png", "Netflix.png", "Disney+.png",
  "Apple.png", "Advertising.png", "Final.png",
  "PayPal.png", "Telegram.png", "Steam.png", "Microsoft.png", "GitHub.png"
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
    policy = "AI"; desc = "Google Services (blackmatrix7 + ACL4SSR)"
    urls = @(
      "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Google/Google.list",
      "https://raw.githubusercontent.com/ACL4SSR/ACL4SSR/master/Clash/Ruleset/Google.list"
    )
  }
  "rules/TikTok.list" = @{
    policy = "TikTok"; desc = "TikTok (blackmatrix7 + ACL4SSR)"
    urls = @(
      "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/TikTok/TikTok.list",
      "https://raw.githubusercontent.com/ACL4SSR/ACL4SSR/master/Clash/Ruleset/TikTok.list"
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
    policy = "MainProxy"; desc = "Spotify (blackmatrix7 + ACL4SSR)"
    urls = @(
      "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Spotify/Spotify.list",
      "https://raw.githubusercontent.com/ACL4SSR/ACL4SSR/master/Clash/Ruleset/Spotify.list"
    )
  }
  "rules/Telegram.list" = @{
    policy = "MainProxy"; desc = "Telegram (blackmatrix7 + ACL4SSR)"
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
  "rules/ProxyGFW.list" = @{
    policy = "MainProxy"; desc = "GFWList (ACL4SSR pre-compiled to QX native)"
    urls = @("https://raw.githubusercontent.com/ACL4SSR/ACL4SSR/master/Clash/ProxyGFWlist.list")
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

foreach ($kv in $multiRuleSources.GetEnumerator()) {
  $raw = @()
  foreach ($u in $kv.Value.urls) {
    $raw += Fetch-Lines $u
  }
  $rules = ConvertTo-QxRules $raw $kv.Value.policy
  Write-RuleFile $kv.Key "# $($kv.Value.desc)" $rules
}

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
  "HOST-SUFFIX, ggpht.com, YouTube"
)
$ytRules = ConvertTo-QxRules ($ytCustom + $ytRaw) "YouTube"
Write-RuleFile "rules/YouTube.list" "# YouTube (blackmatrix7 + ACL4SSR + core)" $ytRules

# AI.list
$aiRaw = @()
$aiRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/OpenAI/OpenAI.list"
$aiRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Claude/Claude.list"
$aiRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Gemini/Gemini.list"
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
  "HOST-SUFFIX, generativelanguage.googleapis.com, AI"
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
  "dji.com", "djicdn.com", "eufylife.com", "anker.com", "igpsport.com", "usmile.com"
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
  "HOST, vip.bz.mgtv.com, AdBlock"
)
$adRules = ConvertTo-QxRules ($adLocalCustom + $adRaw) "AdBlock" $whitelist
Write-RuleFile "rules/AdBlock.list" "# Merged AdBlock + PCDN + HTTPDNS (personal whitelist excluded)" $adRules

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
  "HOST-SUFFIX, jdbible.com, direct"
)
$directAppsRules = ConvertTo-QxRules ($directAppsCustom + $directAppsRaw) "direct"
Write-RuleFile "rules/Direct_Apps.list" "# Direct Apps (Synology / SteamCN / BiliBili / ChinaMedia / Kimi / CN Banks & Tools)" $directAppsRules

# Finance.list (PayPal + HK Banks + Wise + MetaMask/Web3)
$financeRaw = Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/PayPal/PayPal.list"
$financeCustom = @(
  "HOST-SUFFIX, hsbc.com.hk, Finance",
  "HOST-SUFFIX, hsbc.com, Finance",
  "HOST-SUFFIX, bochk.com, Finance",
  "HOST-SUFFIX, za.group, Finance",
  "HOST-SUFFIX, alipayhk.com, Finance",
  "HOST-SUFFIX, alipay.hk, Finance",
  "HOST-SUFFIX, octopus.com.hk, Finance",
  "HOST-SUFFIX, clubsim.com.hk, Finance",
  "HOST-SUFFIX, pccw.com, Finance",
  "HOST-SUFFIX, wise.com, Finance",
  "HOST-SUFFIX, transferwise.com, Finance",
  "HOST-SUFFIX, metamask.io, Finance",
  "HOST-SUFFIX, infura.io, Finance",
  "HOST-SUFFIX, alchemy.com, Finance",
  "HOST-SUFFIX, etherscan.io, Finance",
  "HOST-SUFFIX, coingecko.com, Finance",
  "HOST-SUFFIX, octopuscards.com, Finance",
  "HOST-SUFFIX, cslmobile.com, Finance",
  "HOST-SUFFIX, hkcsl.com, Finance",
  "HOST-SUFFIX, mtr.com.hk, Finance"
)
$financeRules = ConvertTo-QxRules ($financeCustom + $financeRaw) "Finance"
Write-RuleFile "rules/Finance.list" "# Cross-border Finance & HK Banks (PayPal / Wise / HSBC / BOCHK / ZA / Octopus / MetaMask)" $financeRules

# Social.list (Telegram + Twitter/X + Instagram + Facebook + WhatsApp + ProtonMail + Zoom + Strava + Keybase + Delta Chat)
$socialRaw = @()
$socialRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Telegram/Telegram.list"
$socialRaw += Fetch-Lines "https://raw.githubusercontent.com/ACL4SSR/ACL4SSR/master/Clash/Telegram.list"
$socialRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Twitter/Twitter.list"
$socialRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Instagram/Instagram.list"
$socialRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Facebook/Facebook.list"
$socialRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Whatsapp/Whatsapp.list"
$socialRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Protonmail/Protonmail.list"
$socialCustom = @(
  "HOST-SUFFIX, threads.net, Social",
  "HOST-SUFFIX, zoom.us, Social",
  "HOST-SUFFIX, zoom.com, Social",
  "HOST-SUFFIX, strava.com, Social",
  "HOST-SUFFIX, keybase.io, Social",
  "HOST-SUFFIX, delta.chat, Social"
)
$socialRules = ConvertTo-QxRules ($socialCustom + $socialRaw) "Social"
Write-RuleFile "rules/Social.list" "# Overseas Social & Messaging (Telegram / X / Instagram / Threads / Facebook / WhatsApp / ProtonMail / Zoom)" $socialRules

# DevTools.list (GitHub + Adobe + Obsidian + Termius + Tailscale + Brave + Bible + Chatbox + T3)
$devRaw = @()
$devRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/GitHub/GitHub.list"
$devRaw += Fetch-Lines "https://raw.githubusercontent.com/blackmatrix7/ios_rule_script/master/rule/QuantumultX/Adobe/Adobe.list"
$devCustom = @(
  "HOST-SUFFIX, obsidian.md, MainProxy",
  "HOST-SUFFIX, termius.com, MainProxy",
  "HOST-SUFFIX, tailscale.com, MainProxy",
  "HOST-SUFFIX, tailscale.io, MainProxy",
  "HOST-SUFFIX, ts.net, MainProxy",
  "HOST-SUFFIX, brave.com, MainProxy",
  "HOST-SUFFIX, firsty.app, MainProxy",
  "HOST-SUFFIX, firecore.com, MainProxy",
  "HOST-SUFFIX, e-sword.net, MainProxy",
  "HOST-SUFFIX, bible.com, MainProxy",
  "HOST-SUFFIX, youversion.com, MainProxy",
  "HOST-SUFFIX, wedevote.com, MainProxy",
  "HOST-SUFFIX, wd.bible, MainProxy",
  "HOST-SUFFIX, wdbook.com, MainProxy",
  "HOST-SUFFIX, wdbible.com, MainProxy",
  "HOST-SUFFIX, weibible.com, MainProxy",
  "USER-AGENT, *WeDevote*, MainProxy",
  "HOST-SUFFIX, chatboxai.app, MainProxy",
  "HOST-SUFFIX, t3.gg, MainProxy",
  "HOST-SUFFIX, t3.chat, MainProxy",
  "HOST-SUFFIX, youversionapi.com, MainProxy",
  "HOST-SUFFIX, fuyin.tv, MainProxy",
  "HOST-SUFFIX, themoviedb.org, MainProxy",
  "HOST-SUFFIX, tmdb.org, MainProxy",
  "HOST-SUFFIX, thetvdb.com, MainProxy",
  "HOST-SUFFIX, fanart.tv, MainProxy",
  "HOST-SUFFIX, opensubtitles.org, MainProxy",
  "HOST-SUFFIX, trakt.tv, MainProxy",
  "HOST-SUFFIX, blackmagicdesign.com, MainProxy",
  "HOST-SUFFIX, sony.net, MainProxy"
)
$devRules = ConvertTo-QxRules ($devCustom + $devRaw) "MainProxy"
Write-RuleFile "rules/DevTools.list" "# Overseas Dev & Productivity Tools (GitHub / Adobe / Obsidian / Termius / Tailscale / Brave / Bible)" $devRules
Write-Host "`nAll upstream assets synced successfully."
