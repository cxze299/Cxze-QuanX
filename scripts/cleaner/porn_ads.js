/**
 * Cxze-QuanX Universal Adult / Porn Site Ad & Popup Purifier
 * Self-hosted, zero external dependencies, zero floating widgets.
 */
(function () {
  if (typeof $response === "undefined" || !$response || !$response.body) {
    $done({});
    return;
  }

  var headers = $response.headers || {};
  var contentType = "";
  for (var k in headers) {
    if (Object.prototype.hasOwnProperty.call(headers, k) && k.toLowerCase() === "content-type") {
      contentType = String(headers[k] || "").toLowerCase();
      break;
    }
  }

  if (contentType && contentType.indexOf("text/html") === -1 && contentType.indexOf("application/xhtml") === -1) {
    $done({});
    return;
  }

  var body = $response.body;
  if (typeof body !== "string" || body.indexOf('id="cxze-porn-clean"') !== -1) {
    $done({});
    return;
  }

  var url = (typeof $request !== "undefined" && $request && $request.url) ? String($request.url).toLowerCase() : "";

  // 1. Universal ad-network container selectors
  var universalCss = [
    'ins.adsbyexoclick, .adsbyexoclick, ins.adsbytrafficjunky, ins.adsbyjuicyads, [data-exo], div[class*="exo-native"], .exo-native-widget-outer-container',
    'div.asg-interstitial, div.asg-interstitial__mask, div[class*="asg-vpaid"], div[id^="ts_ad_"], .trafficstars_ad, div[id^="sp_ad_"]',
    'iframe[src*="exosrv."], iframe[src*="exoclick."], iframe[src*="magsrv."], iframe[src*="pemsrv."], iframe[src*="realsrv."], iframe[src*="tsyndicate."]',
    'iframe[src*="trafficjunky."], iframe[src*="juicyads."], iframe[src*="jads.co"], iframe[src*="xlivrdr."], iframe[src*="xlviirdr."], iframe[src*="myavlive."]',
    'iframe[src*="adspyglass."], iframe[src*="clickadu."], iframe[src*="popads."], iframe[src*="mnaspm."], iframe[src*="capndr."], iframe[src*="wpadmngr."]',
    'a[href*="trafficjunky.net"], a[href*="exoclick.com"], a[href*="magsrv.com"], a[href*="realsrv.com"], a[href*="juicyads.com"]',
    'a[href*="tsyndicate.com"], a[href*="xlivrdr.com"], a[href*="myavlive.com"], a[href*="clickadu.com"], a[href*="adspyglass.com"]'
  ].join(", ") + " { display: none !important; visibility: hidden !important; height: 0 !important; min-height: 0 !important; max-height: 0 !important; overflow: hidden !important; pointer-events: none !important; }";

  // 2. Site-specific surgical selectors (safe: never hides normal thumbnails)
  var siteRules = [
    {
      match: /pornhub\.com/,
      css: '.cookiesBanner, div[id^="age-verification"], #ageVerificationOverlay, .premiumPromoBannerWrapper, .videoPremiumBlock, #abAlert, #adBlockAlert, #hd-rightColVideoPage > .clearfix:first-child, .adWrapper, #main-container > .abovePlayer, .realsex, #pb_template, #customSkin.backgroundImg, #customSkinCTA, #hd-rightColVideoPage iframe, .adContainer, .ad_title, .ad_title + div, .ad_title + iframe, .js_promoItem, .sniperModeEngaged, a[data-event="header_paid_tabs"], .removeAdsStyle, .underplayerAd, .playerFlvContainer .ad-overlay { display: none !important; }'
    },
    {
      match: /(?:xvideos|xnxx)\.com/,
      css: '#cookies-use-alert, #ad-footer, #ad-footer2, #video-right, #video-sponsor-links, .player-video.xv-cams-block, .thumb-ad, .video-ad, .ad-box, .mozaique .thumb-block.thumb-ad, #v-ad-container, .remove-ads-link { display: none !important; }'
    },
    {
      match: /(?:xhamster|spankbang|eporner)\.com/,
      css: '.wid-spot-container, .spot-list, [data-role="ad-container"], .video-page__ad, .underplayer-ad, .right-ad, .ad-banner, .exo_wrapper, .popunder, #ep_ads, .ep_ad_box { display: none !important; }'
    },
    {
      match: /missav\./,
      css: 'a[href*="//bit.ly/"], div[class*="asg-"], .space-y-2 > div > a[target="_blank"][rel*="nofollow"], div[x-data*="ad"], .pause-ad, #pause-ad, iframe[allow*="autoplay"][src*="creative."] { display: none !important; }'
    },
    {
      match: /(?:91)?jable\d*\./,
      css: '.right-sidebar > .mb-e-30, .gutter-20 > .col-sm-4:has(> .video-img-box a[target="_blank"]), .text-center > a[target="_blank"] > img, #site-content > div.container > section.pb-3.pb-e-lg-40.text-center, a[href*="?banner="], .uu-ads, #jimds-slider { display: none !important; }'
    },
    {
      match: /(?:javdb|javbus|javlibrary)\d*\./,
      css: '.app-desktop-banner, .ban, .ad-box, .ad-list, a[target="_blank"] > img[src^="/ads/"], .sub-header-banner, .top-meta-banner, .movie-panel-info + div a[target="_blank"] img { display: none !important; }'
    },
    {
      match: /(?:supjav|netflav|njav|javtiful|javday|kanav)/,
      css: '.video-wrap > div.right, .simpleToast, .video_iframe_overlay_absolute_background_container, .ads_video_overlay_mobile, .ads_head_banner_container, #ad300250, .ad-section, .banner-ad { display: none !important; }'
    },
    {
      match: /(?:91porn|91porny|91porna|91short|avple|4hu|rou\.video|rouman5|t66y|xchina)/,
      css: 'div:has(> a > .ad_img), .ad_img, .preroll-blocker, .jsv-g1, .couplet-left, .couplet-right, .block-overlay, .grid > div[class^="col-span"]:has(> div[class] > ins), .grid > div[class^="col-span"]:has(> div[class] > div[id^="ts_ad_native"]), a[href*="viidii.info/?https://po88_"], .vjs-overlay-ad { display: none !important; }'
    },
    {
      match: /(?:hanime1|hitomi\.la|e-hentai\.org|exhentai\.org|wnacg|manhuapica)/,
      css: 'a[href*=".labsda.com"], a[href*="ystwfucb.shop"], a[href^="/ad/"], .hanime-ad, .ad-panel, .hitomi-ad { display: none !important; }'
    },
    {
      match: /(?:18comic|jmcomic|jm-comic)/,
      css: '#billboard-modal, #guide-modal, .modal-backdrop, .float-ad, .fixed-ad, .bottom-ad, .top-ad, .ad-area, .ad-banner, .ads-box, [id^="ad_"], [id^="ads_"], [class*="ad-box"], [class*="ads-box"], .bot_add, .top_add, .row.m-0:has(ins), div[style*="z-index: 9999"], div[style*="z-index:9999"] { display: none !important; } body.modal-open, body.no-scroll { overflow: auto !important; padding-right: 0 !important; }'
    }
  ];

  var extraCss = "";
  for (var i = 0; i < siteRules.length; i++) {
    if (siteRules[i].match.test(url)) {
      extraCss += "\n" + siteRules[i].css;
    }
  }

  var styleBlock = '<style id="cxze-porn-clean">\n' + universalCss + extraCss + '\n</style>';

  // 3. Anti-popup, age-gate bypass & click-hijack guard
  var guardScript = '<script id="cxze-porn-guard">\n(function () {\n' +
    '  try {\n' +
    '    var h = (location.hostname || "").toLowerCase();\n' +
    '    var setC = function (n, v) { document.cookie = n + "=" + v + "; path=/; max-age=31536000"; };\n' +
    '    if (/(?:18comic|jmcomic|jm-comic)/.test(h)) {\n' +
    '      setC("cover", "1"); setC("shunt", "1"); setC("guide", "1"); setC("_pop", "1");\n' +
    '    } else if (/pornhub\\.com/.test(h)) {\n' +
    '      setC("accessAgeDisclaimerPH", "1"); setC("accessAgeDisclaimerUK", "1"); setC("cookieConsent", "3");\n' +
    '    } else if (/(?:javdb|javlibrary)/.test(h)) {\n' +
    '      setC("over18", "1"); setC("redirect_to", "%2F");\n' +
    '    } else if (/(?:xvideos|xnxx)\\.com/.test(h)) {\n' +
    '      setC("age_verified", "1");\n' +
    '    }\n' +
    '  } catch (e) {}\n' +
    '\n' +
    '  var getRoot = function (host) {\n' +
    '    var parts = String(host || "").toLowerCase().split(".").filter(Boolean);\n' +
    '    if (parts.length <= 2) return parts.join(".");\n' +
    '    return parts.slice(-2).join(".");\n' +
    '  };\n' +
    '  var curRoot = getRoot(location.hostname);\n' +
    '  var isSameSite = function (targetUrl) {\n' +
    '    if (!targetUrl || targetUrl === "about:blank" || /^javascript:/i.test(targetUrl)) return false;\n' +
    '    try {\n' +
    '      var u = new URL(targetUrl, location.href);\n' +
    '      if (u.protocol !== "http:" && u.protocol !== "https:") return false;\n' +
    '      return getRoot(u.hostname) === curRoot;\n' +
    '    } catch (e) { return false; }\n' +
    '  };\n' +
    '\n' +
    '  var noop = function () {};\n' +
    '  var dummyWin = { closed: false, close: noop, focus: noop, blur: noop, postMessage: noop, location: { href: "" }, document: { write: noop, close: noop } };\n' +
    '  var origOpen = window.open;\n' +
    '  var guardedOpen = function (u) {\n' +
    '    if (isSameSite(u)) {\n' +
    '      try { return origOpen.apply(window, arguments); } catch (e) {}\n' +
    '    }\n' +
    '    return dummyWin;\n' +
    '  };\n' +
    '  try {\n' +
    '    Object.defineProperty(window, "open", { value: guardedOpen, writable: false, configurable: false });\n' +
    '  } catch (e) {\n' +
    '    try { window.open = guardedOpen; } catch (e2) {}\n' +
    '  }\n' +
    '\n' +
    '  try {\n' +
    '    var origAClick = HTMLAnchorElement.prototype.click;\n' +
    '    HTMLAnchorElement.prototype.click = function () {\n' +
    '      var href = this.getAttribute("href") || this.href;\n' +
    '      if (this.target === "_blank" && !isSameSite(href)) return;\n' +
    '      return origAClick.apply(this, arguments);\n' +
    '    };\n' +
    '  } catch (e) {}\n' +
    '\n' +
    '  var isHijackOverlay = function (el) {\n' +
    '    if (!el || el === document.body || el === document.documentElement) return false;\n' +
    '    var tag = (el.tagName || "").toUpperCase();\n' +
    '    if (tag === "VIDEO" || tag === "CANVAS" || tag === "INPUT" || tag === "BUTTON") return false;\n' +
    '    if (el.closest && el.closest("video, .video-js, .plyr, .dplayer, #player, .player")) return false;\n' +
    '    try {\n' +
    '      var st = window.getComputedStyle(el);\n' +
    '      if (!st) return false;\n' +
    '      if (st.position !== "fixed" && st.position !== "absolute") return false;\n' +
    '      var zi = parseInt(st.zIndex, 10);\n' +
    '      if (isNaN(zi) || zi < 99) return false;\n' +
    '      var rect = el.getBoundingClientRect();\n' +
    '      var vw = window.innerWidth || document.documentElement.clientWidth || 1;\n' +
    '      var vh = window.innerHeight || document.documentElement.clientHeight || 1;\n' +
    '      if (rect.width >= vw * 0.85 && rect.height >= vh * 0.85) {\n' +
    '        var op = parseFloat(st.opacity);\n' +
    '        var bg = st.backgroundColor || "";\n' +
    '        var transparent = (op === 0 || bg === "transparent" || bg === "rgba(0, 0, 0, 0)");\n' +
    '        var hasContent = el.querySelector && el.querySelector("video, img, input, form, h1, h2, h3");\n' +
    '        if (transparent && !hasContent) return true;\n' +
    '        if (tag === "A" && !isSameSite(el.href)) return true;\n' +
    '      }\n' +
    '    } catch (e) {}\n' +
    '    return false;\n' +
    '  };\n' +
    '\n' +
    '  var onIntercept = function (e) {\n' +
    '    var t = e.target;\n' +
    '    if (isHijackOverlay(t)) {\n' +
    '      e.preventDefault();\n' +
    '      e.stopImmediatePropagation();\n' +
    '      try { t.remove(); } catch (err) {}\n' +
    '      return;\n' +
    '    }\n' +
    '    var a = t && t.closest ? t.closest("a") : null;\n' +
    '    if (a) {\n' +
    '      var href = a.getAttribute("href") || a.href;\n' +
    '      if (!e.isTrusted && a.target === "_blank" && !isSameSite(href)) {\n' +
    '        e.preventDefault();\n' +
    '        e.stopImmediatePropagation();\n' +
    '      }\n' +
    '    }\n' +
    '  };\n' +
    '  window.addEventListener("click", onIntercept, true);\n' +
    '  window.addEventListener("mousedown", onIntercept, true);\n' +
    '  window.addEventListener("touchstart", onIntercept, { capture: true, passive: false });\n' +
    '\n' +
    '  var cleanDom = function () {\n' +
    '    try {\n' +
    '      var els = document.querySelectorAll("#billboard-modal, #guide-modal, .modal-backdrop, div.asg-interstitial, div.asg-interstitial__mask");\n' +
    '      for (var i = 0; i < els.length; i++) els[i].remove();\n' +
    '      if (document.body) {\n' +
    '        document.body.classList.remove("modal-open", "no-scroll");\n' +
    '        if (document.body.style.overflow === "hidden") document.body.style.overflow = "auto";\n' +
    '      }\n' +
    '    } catch (e) {}\n' +
    '  };\n' +
    '  if (document.readyState === "loading") {\n' +
    '    document.addEventListener("DOMContentLoaded", cleanDom, { once: true });\n' +
    '  } else {\n' +
    '    cleanDom();\n' +
    '  }\n' +
    '  try {\n' +
    '    var mo = new MutationObserver(cleanDom);\n' +
    '    mo.observe(document.documentElement, { childList: true, subtree: true });\n' +
    '  } catch (e) {}\n' +
    '})();\n</script>';

  var injection = styleBlock + "\n" + guardScript;

  if (/<\/head>/i.test(body)) {
    body = body.replace(/<\/head>/i, injection + "\n</head>");
  } else if (/<body[^>]*>/i.test(body)) {
    body = body.replace(/<body[^>]*>/i, function (m) { return m + "\n" + injection; });
  } else {
    body = injection + "\n" + body;
  }

  var newHeaders = {};
  for (var hk in headers) {
    if (Object.prototype.hasOwnProperty.call(headers, hk)) {
      var low = hk.toLowerCase();
      if (low !== "content-security-policy" && low !== "content-security-policy-report-only" && low !== "x-webkit-csp") {
        newHeaders[hk] = headers[hk];
      }
    }
  }

  $done({ body: body, headers: newHeaders });
})();
