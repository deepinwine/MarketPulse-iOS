import WebKit

/// What the shell adds to the page the server sends. The web app is written for browsers, which is why it leaves the
/// viewport zoomable and keeps WebKit's tap highlight, text selection and long-press callouts; an app has none of
/// them. iOS also zooms the whole page when a field set below 16px gains focus, which is every field here.
@MainActor
enum PageScript {
    private static let polish = """
    (function() {
      var style = document.createElement('style');
      style.textContent = '*{-webkit-tap-highlight-color:transparent}'
        + 'body{-webkit-user-select:none;-webkit-touch-callout:none}'
        + 'input,textarea,[contenteditable]{-webkit-user-select:text}';
      document.documentElement.appendChild(style);
    })();
    """

    private static let lockScale = """
    (function() {
      var meta = document.querySelector('meta[name="viewport"]');
      if (!meta) {
        meta = document.createElement('meta');
        meta.name = 'viewport';
        meta.content = 'width=device-width, initial-scale=1, viewport-fit=cover';
        document.head.appendChild(meta);
      }
      var kept = meta.content.split(',').filter(function(part) {
        return part && !/^(maximum-scale|user-scalable)\\s*=/.test(part.trim());
      });
      meta.content = kept.concat('maximum-scale=1', 'user-scalable=no').join(',');
    })();
    """

    static var all: [WKUserScript] {
        [WKUserScript(source: polish, injectionTime: .atDocumentStart, forMainFrameOnly: true),
         WKUserScript(source: lockScale, injectionTime: .atDocumentEnd, forMainFrameOnly: true)]
    }
}
