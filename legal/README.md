# Legal pages of the web version

Whoever offers the web version to others usually needs a legal notice and a privacy policy (in Germany § 5 DDG and Art. 13 GDPR). The files here are templates, not legal advice: have your texts checked.

| File | Page |
| --- | --- |
| `impressum.html`, `impressum_en.html` | legal notice |
| `datenschutz.html`, `datenschutz_en.html` | privacy policy |

1. Copy the pages and replace everything in `[[ ]]`. The rest describes what Cmpl Studio and the CMPL server do with their standard settings. Check it as well, for example how long your server keeps its logs.
2. Put them into `/etc/cmplServer/legal/` on the server. `setupServer.sh` of [CmplServer](https://github.com/MikeSteglich/CmplServer) copies them into the web version, also with each update, and refuses pages that still contain `[[`.

Without the setup script: put them beside `index.html` of the web version.

Cmpl Studio shows a link for each page the server has. The English pages are optional, without them the German ones are shown. The link to the source code is always there, as the AGPL requires. Whoever changes Cmpl Studio changes `sourceCode` in `lib/ui/legal.dart` to the own source code.

## Website

The website of CMPL (`website/`) has a name of its own and needs its own privacy policy: templates are in [`website/`](website/). Fill them in as above and put them into `/etc/cmplServer/legal/site/`. The legal notice of the web version is used for the website, too, unless there is another one in that folder.
