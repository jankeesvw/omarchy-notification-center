.pragma library

// The desktop entry of the app that sent a notification, found by the name the
// notification carries. That name is often not the one on the launcher:
// "Telegram Desktop" is listed as "Telegram", with StartupWMClass
// TelegramDesktop. So once the separators and the case are gone, it has to equal
// the entry's window class, id or name. Never a partial match: the entry found
// here can be launched.
function find(entries, app) {
  var fold = function(text) { return String(text || "").toLowerCase().replace(/[ ._-]+/g, "") }
  var wanted = fold(app)
  if (wanted === "") return null
  var keys = ["startupClass", "id", "name"]
  for (var k = 0; k < keys.length; k++)
    for (var i = 0; i < entries.length; i++)
      if (!entries[i].noDisplay && fold(entries[i][keys[k]]) === wanted) return entries[i]
  return null
}
