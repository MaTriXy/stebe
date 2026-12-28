import { count, escape } from './ui.js'

const area = r => Math.max(1, (r?.width || 0) * (r?.height || 0))
const contains = (r, x, y) => r && x >= r.x && x <= r.x + r.width && y >= r.y && y <= r.y + r.height

async function postJson(url, payload) {
  const res = await fetch(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(payload),
  })
  const data = await res.json().catch(() => ({}))
  if (!res.ok) throw new Error(data.error || `Request failed (${res.status})`)
  return data
}

export async function loadReviewState(live) {
  if (!live) return { comments: [], copy: [], live: false }
  const [cRes, kRes] = await Promise.all([
    fetch('./api/comments', { cache: 'no-store' }),
    fetch('./api/copy', { cache: 'no-store' }),
  ])
  return {
    live: true,
    comments: cRes.ok ? await cRes.json() : [],
    copy: kRes.ok ? await kRes.json() : [],
  }
}

export const apiCreateComment = payload => postJson('./api/comments', payload)
export const apiResolveComment = (id, resolved, resolutionNote = '') =>
  postJson('./api/comments/resolve', { id, resolved, resolutionNote })
export const apiDeleteComment = id => postJson('./api/comments/delete', { id })
export const apiSaveCopy = (copyKey, text, lock = true) => postJson('./api/copy', { copyKey, text, lock })
export const apiUnlockCopy = copyKey => postJson('./api/copy/unlock', { copyKey })

function resolveElementCopyKey(el, copyEntries) {
  if (!el) return ''
  if (el.copyKey) return el.copyKey
  const text = (el.renderedText || '').trim()
  if (!text || !copyEntries?.length) return ''
  const matches = copyEntries.filter(c => c.text === text)
  return matches.length === 1 ? matches[0].copyKey : ''
}

// Map a canvas click in screen points onto the compiler's own element boxes and component bounds.
export function hitTestScreen(screen, xPt, yPt, scrollY = 0, copyEntries = []) {
  const boxes = screen?.boxes
  const src = screen?.site?.sourceLocation
  const hit = {
    screenSiteId: screen?.site?.screenSiteId || '',
    stateId: screen?.ref?.stateId || screen?.ref?.scenarioId || '',
    xPt: Math.round(xPt * 10) / 10,
    yPt: Math.round(yPt * 10) / 10,
    componentName: '',
    controlId: '',
    copyKey: '',
    renderedText: '',
    sourceFile: src?.relativeFilePath || '',
    sourceLine: src?.startLine || 0,
  }
  if (!boxes) return hit
  const elements = (boxes.elements || []).filter(e => {
    const off = (e.scrollStepIndex || 0) ? 0 : scrollY
    return contains(e.framePt, xPt, yPt + off) || contains(e.framePt, xPt, yPt)
  })
  const textHit = elements
    .map(e => ({ e, key: resolveElementCopyKey(e, copyEntries) }))
    .filter(x => x.key)
    .sort((a, b) => area(a.e.framePt) - area(b.e.framePt))[0]
  const ctrlHit = elements.filter(e => e.controlId).sort((a, b) => area(a.framePt) - area(b.framePt))[0]
  const bestEl = textHit?.e || ctrlHit || elements.sort((a, b) => area(a.framePt) - area(b.framePt))[0]
  if (bestEl) {
    hit.copyKey = textHit?.key || resolveElementCopyKey(bestEl, copyEntries) || ''
    hit.controlId = ctrlHit?.controlId || bestEl.controlId || ''
    hit.renderedText = bestEl.renderedText || ''
  }
  const comps = (boxes.componentInstances || [])
    .filter(c => contains(c.framePt, xPt, yPt) || contains(c.framePt, xPt, yPt + scrollY))
    .sort((a, b) => area(a.framePt) - area(b.framePt))
  if (comps[0]) hit.componentName = comps[0].componentName || ''
  return hit
}

export function commentsForScreen(review, screen) {
  const siteId = screen?.site?.screenSiteId
  if (!siteId) return []
  return (review.comments || []).filter(c => c.screenSiteId === siteId)
}

export function renderScreenReviewOverlay(phoneEl, screen, state, review) {
  const display = phoneEl.querySelector('.display')
  if (!display || !screen) return
  let layer = display.querySelector('.pins')
  if (!layer) {
    layer = document.createElement('div')
    layer.className = 'pins'
    display.append(layer)
  }
  const isCurrent = phoneEl.classList.contains('current')
  const mode = state.mode
  let html = ''

  // Copy mode: highlight every compiler-tracked copyKey text box on the focused phone.
  if (mode === 'copy' && isCurrent && screen.boxes?.elements) {
    const copyEntries = review.copy || []
    const locked = new Set(copyEntries.filter(c => c.locked).map(c => c.copyKey))
    const placed = []
    const overlaps = (a, b) => a.x < b.x + b.width && a.x + a.width > b.x && a.y < b.y + b.height && a.y + a.height > b.y
    for (const el of screen.boxes.elements) {
      const key = resolveElementCopyKey(el, copyEntries)
      if (!key || !el.framePt || el.scrollStepIndex) continue
      const r = el.framePt
      if (placed.some(p => p.key === key && overlaps(p.r, r))) continue
      placed.push({ key, r })
      const isLock = locked.has(key)
      const active = review.selectedCopyKey === key
      html += `<button class="copyTarget ${isLock ? 'locked' : ''} ${active ? 'active' : ''}"
        data-copy-key="${escape(key)}"
        title="Edit ${escape(key)}${isLock ? ' (locked)' : ''}"
        style="left:${r.x}px;top:${r.y}px;width:${Math.max(18, r.width)}px;height:${Math.max(16, r.height)}px"></button>`
    }
  }

  // Always show open comment pins on phones; show resolved pins too when browsing resolved comments.
  const showResolved = mode === 'comments' && review.filter === 'resolved'
  const all = review.comments || []
  all.forEach((c, idx) => {
    if (c.screenSiteId !== screen.site?.screenSiteId) return
    if (c.status === 'resolved' && !showResolved) return
    const active = review.selectedCommentId === c.id
    html += `<button class="pin ${c.status === 'resolved' ? 'resolved' : ''} ${active ? 'active' : ''}"
      data-comment-id="${escape(c.id)}"
      title="${escape(c.body)}"
      style="left:${c.xPt}px;top:${c.yPt}px">${idx + 1}</button>`
  })

  if (mode === 'comments' && review.draft && review.draft.screenSiteId === screen.site?.screenSiteId) {
    html += `<span class="pin draft" style="left:${review.draft.xPt}px;top:${review.draft.yPt}px">+</span>`
  }

  layer.innerHTML = html
}

export function commentsPanel(model, state, review) {
  if (!review.live) {
    return '<p>Spatial comments require a live preview server (<code>stebe serve</code>).</p>'
  }
  const all = review.comments || []
  const openCount = all.filter(c => c.status !== 'resolved').length
  const resolvedCount = all.length - openCount
  const filter = review.filter || 'open'
  const items = all
    .map((c, i) => ({ c, num: i + 1 }))
    .filter(({ c }) => filter === 'all' || (filter === 'resolved' ? c.status === 'resolved' : c.status !== 'resolved'))

  let html = `<div class="reviewFilter">
    <button data-comment-filter="open" aria-pressed="${filter === 'open'}">Open (${openCount})</button>
    <button data-comment-filter="resolved" aria-pressed="${filter === 'resolved'}">Resolved (${resolvedCount})</button>
    <button data-comment-filter="all" aria-pressed="${filter === 'all'}">All (${all.length})</button>
  </div>`

  if (review.draft) {
    const d = review.draft
    const chips = [d.componentName, d.copyKey, d.controlId ? 'control' : ''].filter(Boolean)
    html += `<form class="commentComposer" id="commentForm">
      <div class="composerMeta"><strong>Pin on ${escape(d.screenTitle || d.screenSiteId)}</strong>
        <small>(${d.xPt}, ${d.yPt})pt${chips.length ? ' · ' + escape(chips.join(' · ')) : ''}</small></div>
      <textarea id="commentInput" rows="3" placeholder="What should change here?" required>${escape(review.draftText || '')}</textarea>
      <div class="composerActions">
        <button type="submit" class="primaryBtn">Pin comment</button>
        <button type="button" data-do="cancelDraft">Cancel</button>
      </div>
    </form>`
  } else {
    html += `<p class="reviewHint">Click any spot on a phone screen to pin feedback. Agents read these pins over <code>stebe mcp</code>.</p>`
  }

  if (review.error) html += `<p class="reviewError">${escape(review.error)}</p>`
  if (!items.length) {
    return html + `<p>${filter === 'resolved' ? 'No resolved comments yet.' : 'No open comments. Click a screen to add one.'}</p>`
  }

  for (const { c, num } of items) {
    const screen = model.screens.find(s => s.site?.screenSiteId === c.screenSiteId)
    const active = review.selectedCommentId === c.id
    const meta = [c.componentName, c.copyKey, c.sourceFile ? `${c.sourceFile}:${c.sourceLine}` : ''].filter(Boolean)
    html += `<article class="commentCard ${c.status === 'resolved' ? 'resolved' : ''} ${active ? 'active' : ''}">
      <button class="commentJump" data-comment-id="${escape(c.id)}">
        <span class="pinBadge ${c.status === 'resolved' ? 'resolved' : ''}">${num}</span>
        <span><strong>${escape(screen?.title || c.screenSiteId)}</strong>
        ${meta.length ? `<small>${escape(meta.join(' · '))}</small>` : ''}</span>
      </button>
      <p class="commentBody">${escape(c.body)}</p>
      ${c.resolutionNote ? `<p class="resolutionNote">Resolved: ${escape(c.resolutionNote)}</p>` : ''}
      <div class="cardActions">
        <button data-comment-resolve="${escape(c.id)}" data-resolved="${c.status !== 'resolved'}">${c.status === 'resolved' ? 'Reopen' : 'Resolve'}</button>
        <button data-comment-delete="${escape(c.id)}">Delete</button>
      </div>
    </article>`
  }
  return html
}

export function copyPanel(model, state, review) {
  if (!review.live) {
    return '<p>Inline copy editing requires a live preview server (<code>stebe serve</code>).</p>'
  }
  const all = review.copy || []
  const lockedCount = all.filter(c => c.locked).length
  const q = (review.copySearch || '').trim().toLowerCase()
  const onFocus = new Set(
    (state.focus?.boxes?.elements || []).map(e => resolveElementCopyKey(e, all)).filter(Boolean)
  )
  const filtered = all.filter(c =>
    !q || c.copyKey.toLowerCase().includes(q) || c.text.toLowerCase().includes(q)
  )
  const screenEntries = filtered.filter(c => onFocus.has(c.copyKey))
  const otherEntries = filtered.filter(c => !onFocus.has(c.copyKey))

  let html = `<p class="reviewHint">Click any highlighted text on the focused phone or edit below. Saving writes back to <code>.stebe</code> and locks the wording against agent overwrites (${count(lockedCount, 'locked key')}).</p>
    <input class="copySearch" id="copySearch" type="search" placeholder="Filter copy keys or text…" value="${escape(review.copySearch || '')}">`

  if (review.status) html += `<p class="reviewStatus">${escape(review.status)}</p>`
  if (review.error) html += `<p class="reviewError">${escape(review.error)}</p>`

  function renderGroup(heading, entries) {
    if (!entries.length) return ''
    let out = `<h3>${escape(heading)}</h3>`
    for (const c of entries) {
      const active = review.selectedCopyKey === c.copyKey
      const draftVal = review.copyDrafts?.[c.copyKey] ?? c.text
      const dirty = draftVal !== c.text
      out += `<form class="copyCard ${active ? 'active' : ''} ${c.locked ? 'locked' : ''}" data-copy-form="${escape(c.copyKey)}">
        <div class="copyHead">
          <strong>${escape(c.copyKey)}</strong>
          ${c.locked ? '<span class="lockBadge">Locked</span>' : ''}
        </div>
        <small class="copyLoc">${escape(c.file)}:${c.line}</small>
        <input class="copyInput" data-copy-input="${escape(c.copyKey)}" value="${escape(draftVal)}">
        <div class="cardActions">
          <button type="submit" class="primaryBtn" ${dirty || !c.locked ? '' : 'disabled'}>${dirty ? 'Save & Lock' : (c.locked ? 'Locked' : 'Lock')}</button>
          ${c.locked ? `<button type="button" data-copy-unlock="${escape(c.copyKey)}">Unlock</button>` : ''}
        </div>
      </form>`
    }
    return out
  }

  if (state.focus) {
    html += renderGroup(`On ${state.focus.title}`, screenEntries)
    html += renderGroup('All copy', otherEntries)
  } else {
    html += renderGroup('All copy', filtered)
  }
  if (!filtered.length) html += '<p>No matching copy keys.</p>'
  return html
}
