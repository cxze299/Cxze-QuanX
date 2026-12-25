/**
 * Ultra-light X (Twitter) Web GraphQL Ad Cleaner
 * Zero Env() wrapper, zero console I/O, fast substring short-circuit.
 */
(function () {
  if (typeof $response === "undefined" || !$response || !$response.body) {
    $done({});
    return;
  }
  var body = $response.body;
  if (typeof body !== "string" || (body.indexOf("promoted") === -1 && body.indexOf("Promoted") === -1 && body.indexOf("adMetadata") === -1)) {
    $done({});
    return;
  }

  var isAdEntry = function (obj) {
    if (!obj || typeof obj !== "object") return false;
    var id = obj.entryId || "";
    if (typeof id === "string" && (id.indexOf("promoted-tweet") !== -1 || id.indexOf("promoted-trend") !== -1 || id.indexOf("promoted") !== -1)) {
      return true;
    }
    var ic = obj.content && obj.content.itemContent ? obj.content.itemContent : (obj.item && obj.item.itemContent ? obj.item.itemContent : obj.itemContent);
    if (ic && (ic.promotedMetadata || ic.adMetadataContainer)) return true;
    return false;
  };

  var cleanInstructions = function (instructions) {
    if (!Array.isArray(instructions)) return false;
    var changed = false;
    for (var i = 0; i < instructions.length; i++) {
      var ins = instructions[i];
      if (!ins || !Array.isArray(ins.entries)) continue;
      var nextEntries = [];
      for (var j = 0; j < ins.entries.length; j++) {
        var entry = ins.entries[j];
        if (isAdEntry(entry)) {
          changed = true;
          continue;
        }
        if (entry && entry.content && Array.isArray(entry.content.items)) {
          var nextItems = [];
          for (var k = 0; k < entry.content.items.length; k++) {
            var item = entry.content.items[k];
            if (isAdEntry(item)) {
              changed = true;
              continue;
            }
            nextItems.push(item);
          }
          if (nextItems.length !== entry.content.items.length) {
            entry.content.items = nextItems;
          }
          if (nextItems.length === 0) {
            changed = true;
            continue;
          }
        }
        nextEntries.push(entry);
      }
      if (nextEntries.length !== ins.entries.length) {
        ins.entries = nextEntries;
      }
    }
    return changed;
  };

  try {
    var data = JSON.parse(body);
    var d = data && data.data ? data.data : null;
    if (!d) {
      $done({});
      return;
    }
    var modified = false;
    if (d.home && d.home.home_timeline_urt && cleanInstructions(d.home.home_timeline_urt.instructions)) modified = true;
    if (d.threaded_conversation_with_injections_v2 && cleanInstructions(d.threaded_conversation_with_injections_v2.instructions)) modified = true;
    if (d.search_by_raw_query && d.search_by_raw_query.search_timeline && d.search_by_raw_query.search_timeline.timeline && cleanInstructions(d.search_by_raw_query.search_timeline.timeline.instructions)) modified = true;
    if (d.user && d.user.result && d.user.result.timeline_v2 && d.user.result.timeline_v2.timeline && cleanInstructions(d.user.result.timeline_v2.timeline.instructions)) modified = true;
    if (d.user && d.user.result && d.user.result.timeline && d.user.result.timeline.timeline && cleanInstructions(d.user.result.timeline.timeline.instructions)) modified = true;

    if (modified) {
      $done({ body: JSON.stringify(data) });
    } else {
      $done({});
    }
  } catch (e) {
    $done({});
  }
})();
