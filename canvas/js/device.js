import { escape } from './ui.js'

const position = r => `left:${r.x}px;top:${r.y}px;width:${r.width}px;height:${r.height}px`
const image = (src, width, height, x = 0, y = 0, preview = false) =>
  `<img alt="" draggable="false" decoding="async" ${preview?'data-src':'src'}="${escape(src)}" style="${position({x,y,width,height})}">`
const clip = (frame, html) => `<div class="slice" style="${position(frame)}">${html}</div>`

// Off-screen strips and gallery crops can reference many different captures.
// In particular, one crop may reference a whole stitched scroll image.
const visible = new IntersectionObserver(entries => {
  for (const {target, isIntersecting} of entries) {
    if (!target.isConnected) continue
    if (isIntersecting) target.src = target.dataset.src
    else target.removeAttribute('src')
  }
})

export function observePreviews() {
  visible.disconnect()
  for (const img of document.querySelectorAll('img[data-src]')) visible.observe(img)
}

// Prefer the exporter's full stitched scroll capture when present; it already
// spans (0, 0)..(screen.width, screen.height + maxOffsetYPt) in screen points
// with zero fixed-bar seams. Fall back to multi-step slices when absent.
function content(s, region) {
  const v = region.viewportFramePt
  if (region.fullContentPngPath) {
    return image(s.asset(region.fullContentPngPath), s.width, s.height + region.maxOffsetYPt, -v.x, -v.y)
  }
  const frames = new Map([[0,s.image]])
  for (const f of region.offsetFrames) {
    if (f.framePngPath) frames.set(f.offsetYPt, s.asset(f.framePngPath))
  }
  const sorted = [...frames].sort(([a],[b]) => a - b)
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

function topChromeInset(s, v) {
  let maxY = 0
  for (const r of s.boxes?.fixedChromeRectsPt || []) {
    if (r.y <= v.y + 4 && r.y + r.height < v.y + v.height * 0.5) {
      maxY = Math.max(maxY, r.y + r.height - v.y)
    }
  }
  return maxY
}

function scrollPort(s, r, index) {
  const v = r.viewportFramePt
  const thumbTop = v.y + topChromeInset(s, v) + 6
  return `<div class="scroller" data-region="${index}" tabindex="0" aria-label="${escape(s.title)}"
    style="${position(v)}"><div class="content" style="width:${v.width}px;height:${v.height + r.maxOffsetYPt}px">${content(s,r)}</div></div>
    <div class="thumb" data-thumb-top="${thumbTop}" style="left:${v.x+v.width-8}px;top:${thumbTop}px"></div>`
}

function pinnedRects(s) {
  return [...(s.boxes?.fixedChromeRectsPt || []), ...s.scrolls.map(r => r.pinnedBottomPt).filter(Boolean)]
}

export function device(s, interactive = false) {
  if (!s?.image) return '<div class="missing">Capture unavailable</div>'
  const cutout = s.device?.topCutoutKind
  const scroll = interactive && s.scrolls?.length
  const fullScroll = scroll && s.scrolls.some(r => {
    const v = r.viewportFramePt
    return v.x <= 0 && v.y <= 0 && v.width >= s.width && v.height >= s.height
  })
  const fixed = scroll ? pinnedRects(s).map(r =>
    clip(r, image(s.image,s.width,s.height,-r.x,-r.y))).join('') : ''
  return `<div class="device" style="width:${s.width+20}px;height:${s.height+20}px;--radius:${s.device?.cornerRadiusPt ?? 55}px">
    <div class="display" data-cutout="${escape(cutout || 'none')}">
      ${fullScroll ? '' : image(interactive ? s.image : s.thumbnail || s.image,s.width,s.height,0,0,!interactive)}
      ${scroll ? s.scrolls.map((r,i) => scrollPort(s,r,i)).join('') + fixed : ''}
      <svg class="marks" viewBox="0 0 ${s.width} ${s.height}" aria-hidden="true"></svg>
    </div></div>`
}

const overlaps = (a,b) => a.x < b.x+b.width && a.x+a.width > b.x && a.y < b.y+b.height && a.y+a.height > b.y
const covers = (a,b) => a.x <= b.x && a.y <= b.y && a.x+a.width >= b.x+b.width && a.y+a.height >= b.y+b.height

// Prefer an observation clear of the system bars over a partially visible
// row. An app's own inset can legitimately contain a pinned component.
export function unobscured(s, item) {
  const r = item.framePt
  if (!r || r.x < -1 || r.y < -1 || r.x+r.width > s.width+1 || r.y+r.height > s.height+1) return false
  return !(s.boxes?.fixedChromeRectsPt || []).some(bar => overlaps(bar,r))
}

// Frames are in screen points at the recorded step. Convert once to the
// unscrolled position for drawing, cropping and jumping to a finding.
function anchor(s, item) {
  const r = item.framePt
  if (!r) return null
  // The sheet encloses its scrolling content. Its own frame stays put,
  // including its toolbar, even when the last row is many screens away.
  if (item.componentName && item.componentName === s.site?.swiftTypeName) return {r}
  const fixed = pinnedRects(s).some(bar => covers(bar,r))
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
  let src = s.thumbnail || s.image, w = s.width, h = s.height, x = r.x, y = r.y
  if (region?.fullContentPngPath && (offset || !unobscured(s,item))) {
    src = s.asset(region.fullContentPngPath)
    w = s.width
    h = s.height + region.maxOffsetYPt
    y += offset
  } else if (offset && frame?.framePngPath) src = s.asset(frame.framePngPath)
  else if (offset) return ''
  return `<div class="specimen"><div class="crop" style="width:${r.width*scale}px;height:${r.height*scale}px">
    ${image(src,w*scale,h*scale,-x*scale,-y*scale,true)}</div></div>`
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
      const y = r.y + (region ? offset - (ports.get(region)?._scrollY || 0) : 0)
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
    const inner = port.firstElementChild
    const indicator = port.nextElementSibling
    const v = region.viewportFramePt
    const thumbTop = Number(indicator.dataset.thumbTop) || (v.y + 6)
    const track = Math.max(40, v.y + v.height - thumbTop - 10)
    const totalH = v.height + region.maxOffsetYPt
    const length = Math.max(24, track * v.height / totalH)
    indicator.style.height = length + 'px'
    const setScroll = nextY => {
      const clamped = Math.max(0, Math.min(region.maxOffsetYPt, nextY))
      port._scrollY = clamped
      inner.style.transform = `translate3d(0,${-clamped}px,0)`
      const ratio = region.maxOffsetYPt > 0 ? clamped / region.maxOffsetYPt : 0
      indicator.style.transform = `translate3d(0,${ratio * (track - length)}px,0)`
      if (items.length) redraw()
    }
    port._setScroll = setScroll
    port._maxScroll = region.maxOffsetYPt
    port.onkeydown = e => {
      const step = e.key === 'PageDown' ? v.height * 0.7 : e.key === 'PageUp' ? -v.height * 0.7
        : e.key === 'ArrowDown' ? 60 : e.key === 'ArrowUp' ? -60
        : e.key === 'Home' ? -region.maxOffsetYPt : e.key === 'End' ? region.maxOffsetYPt : 0
      if (!step) return
      e.preventDefault()
      setScroll((port._scrollY || 0) + step)
    }
    const target = selected || (component && !items.some(i => !i.scrollStepIndex && unobscured(s,i)) &&
      items.find(i => unobscured(s,i)))
    const a = target && anchor(s,target)
    if (a?.region === region) {
      setScroll(a.offset + a.r.y + a.r.height/2 - v.y - v.height/2)
    } else {
      setScroll(port._scrollY || 0)
    }
  }
  redraw()
}
