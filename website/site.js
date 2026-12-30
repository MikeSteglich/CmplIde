// Language and colours of the code on all pages. The English texts are in the HTML, the others in `texts` of the page
// and, for header and footer, here.
const names = { de: 'Deutsch', en: 'English' };
const common = {
  en: { imprint: 'Legal notice', privacy: 'Privacy' },
  de: {
    navPrograms: 'Programme', navExamples: 'Beispiele', navManuals: 'Handbücher', navDownloads: 'Downloads',
    imprint: 'Impressum', privacy: 'Datenschutz', manual: 'Handbuch (englisch)', source: 'Quellcode',
    by: 'CMPL ist freie Software von Thomas Schleiff und Mike Steglich.',
  },
};
for (const l in names) texts[l] = { ...common[l], ...texts[l] };
const parts = document.querySelectorAll('[data-t]');
for (const e of parts) texts.en[e.dataset.t] ??= e.textContent;
texts.en.pageTitle = document.title;

// legal pages the server has, the original is German
const pages = {};
function showLegal(lang) {
  const links = [['impressum', 'imprint'], ['datenschutz', 'privacy']].flatMap(([page, text]) => {
    const both = [page + '.html', page + '_en.html'];
    const url = (lang === 'de' ? both : both.reverse()).find(u => pages[u]);
    if (!url) return [];
    const a = document.createElement('a');
    a.href = url;
    a.textContent = texts[lang][text];
    return [a];
  });
  document.getElementById('legal').replaceChildren(...links.flatMap((a, i) => i ? [' · ', a] : [a]));
}

const wanted = l => names[(l ?? '').slice(0, 2)] && l.slice(0, 2);
const preferred = navigator.languages.map(wanted).find(l => l) ?? 'en';

function show(lang) {
  document.documentElement.lang = lang;
  for (const e of parts) e.textContent = texts[lang][e.dataset.t] ?? texts.en[e.dataset.t];
  // pictures with German texts
  for (const e of document.querySelectorAll('img[data-de]')) {
    e.dataset.en ??= e.getAttribute('src');
    e.src = e.dataset[lang];
  }
  document.title = texts[lang].pageTitle ?? texts.en.pageTitle;
  document.getElementById('langs').replaceChildren(...Object.entries(names).map(([l, name]) => {
    const b = document.createElement('button');
    b.textContent = l.toUpperCase();
    b.title = name;
    b.lang = l;
    b.setAttribute('aria-pressed', l === lang);
    b.addEventListener('click', () => show(l));
    return b;
  }));
  // a language chosen by hand goes along to the other pages, nothing is stored in the browser
  for (const a of document.querySelectorAll('a[data-page]')) {
    const [page, hash] = a.dataset.page.split('#');
    a.href = page + (lang === preferred ? '' : '?lang=' + lang) + (hash ? '#' + hash : '');
  }
  showLegal(lang);
}
show(wanted(new URLSearchParams(location.search).get('lang')) || preferred);

Promise.all(['impressum', 'impressum_en', 'datenschutz', 'datenschutz_en'].map(async p => {
  const r = await fetch(p + '.html').catch(() => null);
  pages[p + '.html'] = !!r?.ok;
})).then(() => showLegal(document.documentElement.lang));

// colours as in the editor of Cmpl Studio
const rule = /(#.*)|("[^"]*")|(%(?:data|xlsdata|display|arg|opt)\b|\b(?:par|var|obj|con|set|sum|in|max|min|real|integer|binary|defset)\b)|\b(exp|sqrt|ln|sin|cos)\b|\b(\d+(?:\.\d+)?)\b/g;
for (const e of document.querySelectorAll('pre.cmpl')) {
  const text = e.textContent, out = [];
  let end = 0;
  for (const m of text.matchAll(rule)) {
    const kind = m.slice(1).findIndex(x => x !== undefined);
    const part = document.createElement(kind === 2 ? 'b' : 'span');
    part.className = ['c', 's', '', 'f', 'n'][kind];
    part.textContent = m[0];
    out.push(text.slice(end, m.index), part);
    end = m.index + m[0].length;
  }
  e.replaceChildren(...out, text.slice(end));
}
