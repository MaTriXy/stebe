// A recording is evidence from a particular run. Keep it separate from the
// compiler's declared state graph, including when both exist in one bundle.
import { escape as e, icon, count } from './ui.js'

function label(id) {
  const words = id.replaceAll('-', ' ').replaceAll('_', ' ')
  return words.charAt(0).toUpperCase() + words.slice(1)
}

export function showNativeReview({graph, observed, hasTree, root}, entry, catalog) {
  const journeys = observed?.journeys || []
  const frames = new Map()
  const byJourney = new Map()
  for (const route of journeys) {
    byJourney.set(route.journey, route)
    route.frames.forEach((frame, index) => {
      const url = new URL(frame.image, root)
      const thumb = new URL(frame.thumbnail || frame.image, root)
      const ratio = Number(frame.pixelWidth)/Number(frame.pixelHeight)
      if (!url.href.startsWith(root.href) || !thumb.href.startsWith(root.href) || frames.has(frame.id)) throw Error('Invalid recording ' + frame.id)
      frames.set(frame.id, {...frame, index, route, url: url.href, thumb:thumb.href, ratio: Number.isFinite(ratio) && ratio > 0 ? ratio : 402/874})
    })
  }
  const name = entry?.name || graph?.appDisplayName || 'Application'
  const views = graph?.unplacedViews || []
  const selection = new URLSearchParams(location.search)
  let current = byJourney.get(selection.get('recording'))
  let focus = frames.get(selection.get('frame'))
  let compare = [...new Set((selection.get('compare') || '').split(','))].map(id => frames.get(id)).filter(Boolean)
  let choosing = compare.length === 1 || selection.has('pick')
  let inspection = !frames.size || selection.get('view') === 'coverage'
  let scale = 1
  let showControls = selection.has('controls')
  const hasControls = [...frames.values()].some(f => f.control)
  const transitions = new Map()
  for (const frame of frames.values()) {
    if (!frame.from || !frame.control) continue
    const list = transitions.get(frame.from) || []
    list.push(frame)
    transitions.set(frame.from,list)
  }
  const mark = (color) => '<span class="swatch" style="--slot:' + color + '"></span>'
  const routeIndex = route => journeys.indexOf(route)
  const routeName = route => label(route.journey)
  const recorded = route => route.capturedAt ? new Date(route.capturedAt * 1000).toLocaleString(undefined,
    {day:'numeric', month:'short', year:'numeric', hour:'2-digit', minute:'2-digit'}) : ''
  const appOptions = catalog?.apps || []
  const appMenu = appOptions.length > 1 ? '<select aria-label="Application" id="application">' + appOptions.map(a =>
    '<option ' + (a.id === entry?.id ? 'selected ' : '') + 'value="' + e(a.id) + '">' + e(a.name) + '</option>').join('') + '</select>' : e(name)
  const treeLink = hasTree ? '<a href="?app=' + encodeURIComponent(entry?.id || '') + '">App tree</a>' : ''
  const page = document.createElement('section')
  page.id = 'recordings'
  document.title = name + ' · Stebe review'
  page.innerHTML = `
    <div class="record-bar">
      <div class="record-brand"><button data-home>Stebe</button><span>/</span>${appMenu}</div>
      <div class="record-switch">${treeLink}<button data-home id="browse">Screens</button>
        <button id="compare">Compare</button><button id="coverage">Coverage</button></div>
      <div class="record-actions"><button id="smaller" aria-label="Zoom out">−</button>
        <button id="scale">Fit</button><button id="bigger" aria-label="Zoom in">+</button>
        <button id="share">Copy link</button></div>
    </div>
    <div class="record-layout"><div id="runs" role="navigation" aria-label="Recordings"></div>
      <div id="record-content"><div id="record-title"></div><div id="record-body"></div></div>
    </div>`
  document.body.append(page)
  document.body.classList.add('native-review')
  const $ = sel => page.querySelector(sel)
  const body = $('#record-body')
  const info = $('#record-title')
  const compareActive = () => compare.length > 1 && !choosing
  const full = () => !inspection && (focus || compareActive())
  const image = (f, preview=false) => `<img src="${e(preview ? f.thumb : f.url)}" alt="${e(f.title)}" loading="lazy" decoding="async" draggable="false">`
  const number = f => String(f.index + 1).padStart(2, '0')
  function place() {
    const params = new URLSearchParams()
    if (entry?.id) params.set('app',entry.id)
    if (inspection) params.set('view','coverage')
    else if (hasTree) params.set('view','recordings')
    if (current) params.set('recording',current.journey)
    if (focus) params.set('frame',focus.id)
    if (compare.length) params.set('compare',compare.map(f=>f.id).join(','))
    if (choosing) params.set('pick','1')
    if (showControls) params.set('controls','1')
    history.replaceState(null,'','?' + params)
  }
  function navigation() {
    $('#runs').innerHTML = `<div class="record-label">Native recordings</div>
      <button data-all aria-pressed="${!current && !inspection && !compareActive()}">All captures <span>${frames.size}</span></button>` +
      journeys.map((j,i) => `<button data-run="${i}" aria-pressed="${current === j && !inspection && !compareActive()}">${mark(i)}${e(routeName(j))}<span>${j.frames.length}</span></button>`).join('') +
      `<div class="record-note"><strong>Observed in the app</strong>Arrows follow recorded actions. Other paths may exist.</div>`
    $('#browse').setAttribute('aria-pressed',String(!inspection && !choosing && !compareActive()))
    $('#coverage').setAttribute('aria-pressed',String(inspection))
    $('#compare').setAttribute('aria-pressed',String(choosing || compareActive()))
    $('#compare').disabled = frames.size < 2
    $('#browse').disabled = !frames.size
    $('#compare').textContent = choosing ? 'Cancel' : 'Compare'
    $('#record-content').classList.toggle('detail',!!full())
    $('#record-content').classList.toggle('picking',choosing)
    for (const item of page.querySelectorAll('#smaller,#scale,#bigger')) item.disabled = inspection
  }
  function coverage() {
    info.innerHTML = '<h1>Coverage</h1>'
    body.innerHTML = `<div class="coverage-notes">
      <h2>Recorded in the host app</h2><p>${count(frames.size,'capture')} across ${count(journeys.length,'recording')}. A recording covers the states reached during that run.</p>
      ${journeys.map(j => `<button data-run="${routeIndex(j)}">${e(routeName(j))} · ${count(j.frames.length,'capture')} · ${e(recorded(j))}</button>`).join('')}
      <h2>Declared in Stebe</h2><p>${count(graph?.screenSites?.length || 0,'screen')} · ${count(graph?.transitionEdges?.length || 0,'transition')} · ${count(graph?.renderedFragments?.length || 0,'preview')}</p>
      ${(graph?.presentationWarnings || []).map(w => `<p><strong>${e(w.title)}</strong><br>${e(w.detail)}</p>`).join('')}
      ${views.map(v=>`<div><strong>${e(v.viewName)}</strong><br>${e(v.eventNames.join(' · ') || 'No declared events')}</div>`).join('')}
      ${!frames.size ? '<p>Import a native recording or build a screenflow to review screens here.</p>' : ''}
      </div>`
  }
  function grid() {
    const routes = current ? [current] : journeys
    info.innerHTML = choosing ? `<h1>Choose screens</h1><span>${compare.length} selected</span><button data-show ${compare.length < 2 ? 'disabled' : ''}>Compare selected</button>` :
      `<h1>${e(current ? routeName(current) : 'All captures')}</h1><span>${count(current ? current.frames.length : frames.size,'capture')}</span>`
    body.innerHTML = routes.map(route => `<section class="record-run">
      ${current ? '' : `<button class="run-link" data-run="${routeIndex(route)}">${mark(routeIndex(route))}${e(routeName(route))} ${icon('next')}</button>`}
      <div class="record-grid">${route.frames.map(({id}) => {
        const f = frames.get(id)
        const before = frames.get(f.from)
        const position = compare.indexOf(f)
        return `<button class="frame" data-frame="${e(id)}" aria-pressed="${position >= 0}">
          <span class="screen-image" style="--ratio:${f.ratio}">${image(f,true)}${position >= 0 ? '<b>'+ (position + 1) +'</b>' : ''}</span>
          <span class="frame-title"><small>${number(f)}</small>${e(f.title)}</span>
          <span class="frame-action">${before ? number(before) + ' → ' : ''}${e(f.action)}</span></button>`
      }).join('')}</div></section>`).join('')
  }
  function hotspots(frame,pane) {
    return (transitions.get(frame.id) || []).map(next => {
      const {x,y,width,height} = next.control
      if (![x,y,width,height].every(Number.isFinite)) return ''
      // Accessibility bounds can include clipped artwork and neighbouring
      // controls. Mark the centre without covering the rest of the screen.
      return `<button class="record-target" data-target="${e(next.id)}" data-pane="${pane}"
        style="left:${100*(x+width/2)}%;top:${100*(y+height/2)}%;width:${100*width}%;height:${100*height}%"
        title="${e(next.action)}" aria-label="Follow ${e(next.action)}"></button>`
    }).join('')
  }
  function detail(changedPane) {
    const showing = focus ? [focus] : compare
    info.innerHTML = `<button data-back>${icon('back')} Screens</button>
      <h1>${focus ? e(routeName(focus.route)) : 'Compare'}</h1>
      ${hasControls ? '<button id="targets" aria-pressed="'+showControls+'">Taps</button>' : ''}
      ${focus ? '' : '<button data-edit>Choose screens</button>'}`
    body.classList.toggle('show-targets',showControls)
    function pane(f,i) {
      const route = f.route
      return `<section class="record-pane">
        <div class="record-caption" title="${e(recorded(route))}">${mark(routeIndex(route))}<strong>${e(focus ? f.title : routeName(route))}</strong>
          <label class="record-jump">${f.index + 1} / ${route.frames.length} ${icon('down')}
          <select aria-label="Jump to a screen in ${e(routeName(route))}" data-pane="${i}">${route.frames.map((item,k)=>
            `<option value="${k}" ${k===f.index?'selected':''}>${k+1} · ${e(item.title)}</option>`).join('')}</select></label></div>
        <div class="record-zoom"><div class="record-size"><div class="record-picture" style="--ratio:${f.ratio}">
          <a href="${e(f.url)}" target="_blank" rel="noopener" title="Open original capture">${image(f)}</a>${hotspots(f,i)}
        </div></div></div>
        <div class="record-step"><button data-step="-1" data-pane="${i}" aria-label="Previous in ${e(routeName(route))}" ${f.index ? '' : 'disabled'}>${icon('back')}</button>
          <span>${focus ? '' : '<b>'+e(f.title)+'</b>'}${e(f.action)}</span>
          <button data-step="1" data-pane="${i}" aria-label="Next in ${e(routeName(route))}" ${f.index + 1 < route.frames.length ? '' : 'disabled'}>${icon('next')}</button></div>
      </section>`
    }
    const previous = body.querySelectorAll('.record-pane')[changedPane]
    if (previous) previous.outerHTML = pane(showing[changedPane],changedPane)
    else body.innerHTML = `<div class="record-pair" style="--columns:${showing.length}">` + showing.map(pane).join('') + '</div>'
  }
  function render() {
    navigation()
    if (inspection) coverage()
    else if (full()) detail()
    else grid()
    body.scrollTop = 0
    place()
    zoom(0)
  }
  function zoom(change) {
    scale = Math.max(.55,Math.min(3,scale+change))
    page.style.setProperty('--magnification',scale)
    $('#scale').textContent = Math.abs(scale-1)<.01 ? 'Fit' : Math.round(scale*100)+'%'
  }
  function step(index,delta) {
    const f = focus || compare[index]
    const next = f?.route.frames[f.index + delta]
    if (!next) return
    const left = body.scrollLeft
    if (focus) focus = frames.get(next.id)
    else compare[index] = frames.get(next.id)
    detail(index)
    body.scrollLeft = left
    place()
  }
  function browse(route) {
    inspection = false
    current = route
    focus = null
    if (!choosing) compare = []
    render()
  }
  body.onchange = event => {
    const picker = event.target.closest('select[data-pane]')
    if (!picker) return
    const index = Number(picker.dataset.pane)
    step(index, Number(picker.value) - (focus || compare[index]).index)
  }
  const select = $('#application')
  if (select) select.onchange = () => { location.search = new URLSearchParams({app:select.value}) }
  body.addEventListener('error', event => {
    if (event.target.tagName === 'IMG') event.target.alt = 'Capture unavailable'
  },true)
  page.onclick = async event => {
    const button = event.target.closest('button')
    if (!button) return
    const data = button.dataset
    if (button.id === 'share') {
      try {
        await navigator.clipboard.writeText(location.href)
        button.textContent = 'Copied'
        setTimeout(() => {button.textContent='Copy link'},1700)
      } catch { window.prompt('Copy this link',location.href) }
      return
    }
    if (button.id === 'scale') { scale=1; return zoom(0) }
    if (button.id === 'smaller' || button.id === 'bigger') return zoom(button.id === 'bigger' ? .2 : -.2)
    if (button.id === 'targets') {
      showControls = !showControls
      button.setAttribute('aria-pressed',String(showControls))
      body.classList.toggle('show-targets',showControls)
      place()
      return
    }
    if (data.target) {
      const index = Number(data.pane)
      return step(index,frames.get(data.target).index - (focus || compare[index]).index)
    }
    if (data.step) return step(Number(data.pane), Number(data.step))
    if (data.home !== undefined || data.all !== undefined) {
      if (!frames.size) return
      if (data.home !== undefined) choosing = false
      return browse(null)
    }
    if (data.run !== undefined) return browse(journeys[data.run])
    if (data.back !== undefined) return browse(current)
    if (button.id === 'coverage') {
      inspection = true
      compare = []; focus = null; choosing = false
    } else if (button.id === 'compare' || data.edit !== undefined) {
      inspection = false
      if (choosing) { choosing=false; compare=[] }
      else {
        if (focus) compare=[focus]
        choosing=true; focus=null; current=null
      }
    } else if (data.show !== undefined) choosing = false
    else if (data.frame) {
      const frame = frames.get(data.frame)
      if (!choosing) focus = frame
      else {
        if (compare.includes(frame)) compare = compare.filter(f => f !== frame)
        else compare.push(frame)
        const y = body.scrollTop
        render()
        body.scrollTop = y
        return
      }
    } else return
    render()
  }
  window.onkeydown = event => {
    if (event.target.matches('select,input,textarea') || event.metaKey || event.altKey || event.ctrlKey) return
    if (event.key === 'Escape' && frames.size) { choosing = false; browse(current) }
    if (!full()) return
    if (event.key === 'ArrowLeft' || event.key === 'ArrowRight')
      step(Number(event.target.closest('[data-pane]')?.dataset.pane || 0), event.key === 'ArrowRight' ? 1 : -1)
  }
  render()
}
