/**
 * 18comic / JMComic 网页广告、弹窗、悬浮窗与跳转劫持深度净化（自托管零外链版）
 * 融合 limbopro/Adblock4limbo 选择器与免弹窗 Cookie / 滚动锁修复机制
 */
(function () {
  try {
    const headers = $response.headers || {};
    const contentType = headers["Content-Type"] || headers["content-type"] || "";
    let body = $response.body;
    if (!body || typeof body !== "string" || !contentType.toLowerCase().includes("text/html")) {
      $done({});
      return;
    }

    const injectPayload = `
<style id="cxze-18comic-clean">
#billboard-modal, .billboard-modal, #guide-modal, #adsbox, .adsbyexoclick,
.top-a2db, .bot-per, .bot-per-context, .bot-per-times, .div-bf-pv,
.float-right-daily, .float-right-image, .div_sticky2, .div2_sticky2,
.modal-body > ul.pop-list, [data-exo],
div[data-group^="skyscraper_"], div[data-group^="photo_center_games_"],
div[data-group="content_page"], div[data-group="all_bottom"],
div[data-group^="album_"], div[data-group^="forum_"],
div[data-group][data-width="300"],
div[data-height="250"][data-width="300"],
div[data-height="90"][data-width="728"],
div[data-height="264"][data-width="956"],
iframe[width="300"][height="250"], iframe[width="728"][height="90"],
div[style="position: absolute;bottom: 0px;z-index: 10;"],
.container > div[style^="margin-bottom:"]:has(> div.col-lg-3 > div[data-exo]),
.container > div[style^="padding:"]:has(> [data-group="content_page"]),
#wrapper > div.hidden-lg:has(> div[class*="sticky"]),
a[target="_blank"][rel*="nofollow"] > img[src*=".gif"],
a[href*=".taobao.com"],
a[href^="http"]:not([href*="18comic"]):not([href*="jmcomic"]):not([href*="jm-comic"]):not([href*="jm365"]) > img,
a[href^="//"]:not([href*="18comic"]):not([href*="jmcomic"]):not([href*="jm-comic"]) > img,
a[href^="http"]:not([href*="18comic"]):not([href*="jmcomic"]):not([href*="jm-comic"]) > div[style*="background"] {
  display: none !important;
  visibility: hidden !important;
  pointer-events: none !important;
  opacity: 0 !important;
  height: 0 !important;
  max-height: 0 !important;
  overflow: hidden !important;
}
</style>
<script>
(function(){
  try {
    var exp = "; path=/; max-age=31536000";
    document.cookie = "cover=1" + exp;
    document.cookie = "shunt=1" + exp;
    document.cookie = "guide=1" + exp;
  } catch(e) {}

  var origOpen = window.open;
  window.open = function(u) {
    if (typeof u === "string" && !/(18comic|jmcomic|jm-comic|jm365)/i.test(u)) {
      return null;
    }
    return origOpen ? origOpen.apply(window, arguments) : null;
  };

  function cleanModals() {
    var chk = document.getElementById("chk_cover");
    if (chk && typeof chk.click === "function") { try { chk.click(); } catch(e) {} }
    var bad = document.querySelectorAll("#billboard-modal, .billboard-modal, #guide-modal");
    for (var i = 0; i < bad.length; i++) { bad[i].remove(); }
    var activeModal = document.querySelector(".modal.in:not(#billboard-modal):not(#guide-modal), .modal.show:not(#billboard-modal):not(#guide-modal)");
    if (!activeModal) {
      var drops = document.querySelectorAll(".modal-backdrop");
      for (var j = 0; j < drops.length; j++) { drops[j].remove(); }
      if (document.documentElement) {
        document.documentElement.classList.remove("modal-open", "no-scroll");
        document.documentElement.style.overflowY = "auto";
      }
      if (document.body) {
        document.body.classList.remove("modal-open", "no-scroll");
        document.body.style.overflowY = "auto";
      }
    }
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", cleanModals);
  } else {
    cleanModals();
  }
  setTimeout(cleanModals, 350);
  setTimeout(cleanModals, 1200);
})();
</script>`;

    let modified = false;
    if (/<head\b[^>]*>/i.test(body)) {
      body = body.replace(/<head\b[^>]*>/i, (m) => m + injectPayload);
      modified = true;
    } else if (/<\/body>/i.test(body)) {
      body = body.replace(/<\/body>/i, injectPayload + "</body>");
      modified = true;
    }

    if (!modified) {
      $done({});
      return;
    }

    const newHeaders = { ...headers };
    delete newHeaders["Content-Security-Policy"];
    delete newHeaders["content-security-policy"];
    $done({ headers: newHeaders, body });
  } catch (err) {
    $done({});
  }
})();
