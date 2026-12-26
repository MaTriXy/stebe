import { escape } from './ui.js'

const position = r => `left:${r.x}px;top:${r.y}px;width:${r.width}px;height:${r.height}px`
const image = (src, width, height, x = 0, y = 0) =>
  `<img alt="" draggable="false" src="${escape(src)}" style="${position({x,y,width,height})}">`
const clip = (frame, html) => `<div class="slice" style="${position(frame)}">${html}</div>`

// Prefer complete screen captures when available. They provide a common
// coordinate space with measured frames, even for an inset scroll viewport.
function content(s, region) {
  const v = region.viewportFramePt
  const frames = new Map([[0,s.image]])
  for (const f of region.offsetFrames) {
    if (f.framePngPath) frames.set(f.offsetYPt, s.asset(f.framePngPath))
  }
  const sorted = [...frames].sort(([a],[b]) => a - b)
  const complete = frames.has(region.maxOffsetYPt) &&
    sorted.every(([y],i) => !i || y - sorted[i-1][0] <= v.height)
  if (!complete && region.fullContentPngPath) {
    const inset = region.contentInsetsPt
    return image(s.asset(region.fullContentPngPath), region.contentWidthPt || v.width,
      region.contentHeightPt || v.height + region.maxOffsetYPt, inset?.leading || 0, inset?.top || 0)
  }
  // Split the overlap between adjacent screenshots, keeping the capture
  // edges (which can include fixed bars) out of the middle of the list.
  let start = 0
  return sorted.map(([y,src],i) => {
    const next = sorted[i+1]?.[0] ?? y+v.height
    const end = Math.min(y+v.height, (y+v.height+next)/2)
    const top = Math.max(start,y)
    start = end
    return clip({x:0, y:top, width:v.width, height:end-top},
      image(src, s.width, s.height, -v.x, y-top-v.y))
  }).join('')
}

function scrollPort(s, r, index) {
  const v = r.viewportFramePt
  return `<div class="scroller" data-region="${index}" tabindex="0" aria-label="${escape(s.title)}"
    style="${position(v)}"><div class="content" style="height:${v.height + r.maxOffsetYPt}px">${content(s,r)}</div></div>
    <div class="thumb" style="left:${v.x+v.width-8}px;top:${v.y+5}px"></div>`
}

export function device(s, interactive = false) {
  if (!s?.image) return '<div class="missing">Capture unavailable</div>'
  const cutout = s.device?.topCutoutKind
  const scroll = interactive && s.scrolls.length
  const fixed = scroll ? s.boxes.fixedChromeRectsPt.map(r =>
    clip(r, image(s.image,s.width,s.height,-r.x,-r.y))).join('') : ''
  return `<div class="device" style="width:${s.width+20}px;height:${s.height+20}px;--radius:${s.device?.cornerRadiusPt ?? 55}px">
    <div class="display" data-cutout="${escape(cutout || 'none')}">
      ${image(s.image,s.width,s.height)}
      ${scroll ? s.scrolls.map((r,i) => scrollPort(s,r,i)).join('') + fixed : ''}
      <svg class="marks" viewBox="0 0 ${s.width} ${s.height}" aria-hidden="true"></svg>
    </div></div>`
}

const overlaps = (a,b) => a.x < b.x+b.width && a.x+a.width > b.x && a.y < b.y+b.height && a.y+a.height > b.y
const covers = (a,b) => a.x <= b.x && a.y <= b.y && a.x+a.width >= b.x+b.width && a.y+a.height >= b.y+b.height

// Frames are in screen points at the recorded step. Convert once to the
// unscrolled position for drawing, cropping and jumping to a finding.
function anchor(s, item) {
  const r = item.framePt
  if (!r) return null
  const fixed = s.boxes?.fixedChromeRectsPt.some(c => covers(c,r))
  const region = s.scrolls.find(v => overlaps(v.viewportFramePt,r)) ||
    (s.scrolls.length === 1 && r.y >= s.height ? s.scrolls[0] : null)
  if (!region || (fixed && !item.scrollStepIndex)) return {r}
  const frame = region.offsetFrames.find(f => f.stepIndex === item.scrollStepIndex)
  if (item.scrollStepIndex && !frame) return null
  return {r, region, frame, offset:frame?.offsetYPt || 0}
}

export function crop(s, item) {
  const a = anchor(s,item)
  if (!a || !s.image) return ''
  const {r,region,frame,offset} = a
  if (!(r.width > 0 && r.height > 0)) return ''
  const scale = Math.min(1, 238/r.width, 128/r.height)
  let src = s.image, w = s.width, h = s.height, x = r.x, y = r.y
  if (frame?.framePngPath) src = s.asset(frame.framePngPath)
  else if (region?.fullContentPngPath && (offset || r.y+r.height > s.height)) {
    const v = region.viewportFramePt
    src = s.asset(region.fullContentPngPath)
    w = region.contentWidthPt || v.width
    h = region.contentHeightPt || v.height + region.maxOffsetYPt
    x -= v.x + (region.contentInsetsPt?.leading || 0)
    y += offset - v.y - (region.contentInsetsPt?.top || 0)
  } else if (offset) return ''
  return `<div class="specimen"><div class="crop" style="width:${r.width*scale}px;height:${r.height*scale}px">
    ${image(src,w*scale,h*scale,-x*scale,-y*scale)}</div></div>`
}

export function badge(issue) {
  return `<span class="index ${issue.warn?'warn':''}">${issue.number}</span>`
}

function callouts(node, items, zoom) {
  const layer = node.querySelector('.callouts')
  const gap = 29 / zoom
  let last = -Infinity
  const sorted = items.sort((a,b) => a.mid - b.mid)
  for (const item of sorted) {
    item.y = last = Math.max(last + gap, item.mid)
  }
  const height = node.offsetHeight
  let limit = height - gap/2
  for (const item of sorted.reverse()) {
    item.y = Math.min(item.y,limit)
    limit = item.y-gap
  }
  layer.innerHTML = sorted.map(({issue,mid,x,y,active}) => {
    const end = node.offsetWidth + 18/zoom
    const top = Math.min(mid,y)-3, h = Math.abs(mid-y)+6
    return `<svg style="top:${top}px" width="${end}" height="${h}" viewBox="0 0 ${end} ${h}">
      <path class="${issue.warn?'warn':''}" d="M${x} ${mid-top} H${node.offsetWidth-7} L${end} ${y-top}"/></svg>
      <button class="number ${active?'active':''}" aria-label="${escape(issue.summary || issue.code)}"
        style="top:${y}px;left:${end}px" data-issue="${issue.number}">${badge(issue)}</button>`
  }).join('')
}

export function inspect(node, s, {redline, selected, component, current}) {
  const ports = new Map()
  const items = redline ? s.issues : component?.instances.get(s) || []
  const rails = redline ? (s.audit?.rails || []).map(r =>
    `<line x1="${r.xPt}" x2="${r.xPt}" y1="${r.minYPt}" y2="${r.maxYPt}"/>`).join('') : ''
  const marks = node.querySelector('.marks')
  if (!marks) return
  function redraw() {
    const labels = []
    let html = rails
    for (const item of items) {
      const a = anchor(s,item)
      if (!a) continue
      const {r,region,offset} = a
      const y = r.y + (region ? offset - (ports.get(region)?.scrollTop || 0) : 0)
      const v = region?.viewportFramePt
      const top = v ? Math.max(v.y,y) : y
      const bottom = v ? Math.min(v.y+v.height,y+r.height) : y+r.height
      if (bottom < top || bottom < 0 || top > s.height) continue
      const active = selected === item
      const attrs = redline ? `data-issue="${item.number}" class="${item.warn?'warn':''} ${active?'active':''}"` : 'class="instance"'
      html += `<rect ${attrs} x="${r.x}" y="${top}" width="${r.width}" height="${Math.max(1,bottom-top)}"/>`
      if (current && redline) labels.push({issue:item, mid:(top+bottom)/2+10, x:r.x+r.width+10, active})
    }
    marks.innerHTML = html
    if (current && redline) callouts(node, labels, node.getBoundingClientRect().width/node.offsetWidth)
  }
  for (const port of node.querySelectorAll('.scroller')) {
    const region = s.scrolls[port.dataset.region]
    ports.set(region,port)
    const indicator = port.nextElementSibling
    const track = port.clientHeight-10
    const length = Math.max(20,track*port.clientHeight/port.scrollHeight)
    indicator.style.height = length+'px'
    const update = () => {
      indicator.style.transform = 'translateY('+port.scrollTop*(track-length)/region.maxOffsetYPt+'px)'
      redraw()
    }
    port.onscroll = update
    const a = selected && anchor(s,selected)
    if (a?.region === region) {
      const v = region.viewportFramePt
      port.scrollTop = a.offset + a.r.y + a.r.height/2 - v.y - v.height/2
    }
    update()
  }
  redraw()
}
