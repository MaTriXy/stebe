export const $ = selector => document.querySelector(selector)
export const mobile = () => matchMedia('(max-width:760px)').matches
export const escape = value => String(value).replaceAll('&', '&amp;').replaceAll('<', '&lt;')
  .replaceAll('>', '&gt;').replaceAll('"', '&quot;')
export const count = (n, label) => n + ' ' + label + (n === 1 ? '' : 's')
const paths = {
  close:'M5 5l10 10M5 15 15 5', back:'M12 4l-6 6 6 6', next:'M8 4l6 6-6 6',
  up:'M4 13l6-6 6 6', down:'M4 7l6 6 6-6',
  sun:'M10 1v2m0 14v2M1 10h2m14 0h2M4 4l1 1m10 10 1 1M4 16l1-1M15 5l1-1M6 10a4 4 0 1 0 8 0 4 4 0 1 0-8 0',
  moon:'M17 11a7 7 0 0 1-8-8 7 7 0 1 0 8 8Z',
}
export const icon = key => '<svg aria-hidden="true" viewBox="0 0 20 20"><path d="' + paths[key] + '"/></svg>'
export const button = (key, label, action) =>
  `<button class="iconBtn" aria-label="${label}" title="${label}" data-do="${action}">${icon(key)}</button>`
