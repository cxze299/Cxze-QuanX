/**
 * Zero-RTT local link unwrapper for Instagram / Threads / Facebook / Reddit
 * Runs via script-analyze-echo-response (0 network requests, strips tracking params).
 */
(function () {
  var reqUrl = (typeof $request !== "undefined" && $request && $request.url) ? String($request.url) : "";
  var m = reqUrl.match(/[?&](?:u|url)=([^&#]+)/i);
  if (!m || !m[1]) {
    $done({});
    return;
  }

  var target = m[1];
  for (var i = 0; i < 2; i++) {
    try {
      var dec = decodeURIComponent(target);
      if (dec === target) break;
      target = dec;
    } catch (e) {
      break;
    }
  }

  if (!/^https?:\/\//i.test(target)) {
    $done({});
    return;
  }

  // Strip common cross-site tracking parameters without touching hash or functional params
  var hashIdx = target.indexOf("#");
  var hashPart = hashIdx !== -1 ? target.slice(hashIdx) : "";
  var basePart = hashIdx !== -1 ? target.slice(0, hashIdx) : target;
  var qIdx = basePart.indexOf("?");
  if (qIdx !== -1) {
    var pathPart = basePart.slice(0, qIdx);
    var queryPart = basePart.slice(qIdx + 1);
    var kept = [];
    var pairs = queryPart.split("&");
    var stripRe = /^(?:fbclid|igshid|igsh|mibext|rdt_cid|utm_source|utm_medium|utm_campaign|utm_term|utm_content)$/i;
    for (var j = 0; j < pairs.length; j++) {
      if (!pairs[j]) continue;
      var eqIdx = pairs[j].indexOf("=");
      var key = eqIdx !== -1 ? pairs[j].slice(0, eqIdx) : pairs[j];
      if (!stripRe.test(key)) {
        kept.push(pairs[j]);
      }
    }
    basePart = kept.length > 0 ? (pathPart + "?" + kept.join("&")) : pathPart;
  }

  var cleanTarget = basePart + hashPart;
  $done({
    status: "HTTP/1.1 302 Found",
    headers: {
      "Location": cleanTarget,
      "Cache-Control": "no-store"
    },
    body: ""
  });
})();
