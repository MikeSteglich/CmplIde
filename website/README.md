# Website of CMPL

Static pages in German and English without a build step: `index.html`, `examples.html`, `download.html`. The English texts are in the HTML, the German ones at the end of each page; `site.js` chooses the language. Nothing is loaded from other servers and nothing is stored in the browser.

The server adds these files beside the pages: `cmpl-manual.html`, and `impressum.html`, `datenschutz.html` (optional also `_en`) which use `legal.css` and `favicon.png`. No address is fixed in the files: `setupServer.sh` replaces `@SITE_URL@` (this website) and `@APP_URL@` (Cmpl Studio in the browser), both without a slash at the end.

The links to the packages have to stay in the HTML of `download.html`: pip reads them there (`--find-links`). The files in `examples` are shown in `examples.html` too, change both.

The look follows logisticslab.org: colours of Cmpl Studio, fonts of the system. The first model on `index.html` is `examples/first.cmpl`.

The pictures of Cmpl Studio (`img/studio-de.png`, `img/studio-en.png`) show the transport example of `assets/example` after solving.
