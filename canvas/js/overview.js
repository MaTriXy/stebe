import { $, escape, icon, mobile } from './ui.js'
import { device } from './device.js'

const worldLabel = id => id.replace(/([a-z0-9])([A-Z])/g, '$1 $2')
  .replaceAll('_',' ').replace(/^./, c => c.toUpperCase())

// A branch contains exactly the same descendants as the canvas and outline.
export function branch(root) {
  return [root, ...root.children.flatMap(branch)]
}

function destinations(screen) {
  if (!screen.children.length) return ''
  return '<ul>' + screen.children.map(child =>
    `<li><button data-screen="${child.index}" title="${escape(child.link.humanLabel || child.title)}">
      ${escape(child.title)}</button>${destinations(child)}</li>`).join('') + '</ul>'
}

function column(root, width, entry) {
  const scale = width/(root.width+20)
  const name = escape(root.title)
  return `<section class="treeBranch">
    <button class="branchName" data-branch="${root.index}" title="Open ${name} branch">
      <strong>${name}</strong>${entry ? '<span>Start</span>' : ''}${icon('next')}
    </button>
    <button class="rootFrame" data-screen="${root.index}" aria-label="Inspect ${name}"
      style="height:${scale*(root.height+20)}px;--scale:${scale}">${device(root)}</button>
    ${destinations(root)}
  </section>`
}

function samplePicker(model) {
  if (model.worlds.length < 2) return ''
  const options = model.worlds.map(id => new Option(worldLabel(id), id, id === model.world).outerHTML)
  return `<label class="choice sampleChoice"><b>${escape(worldLabel(model.world))}</b>
    <select aria-label="Sample data" id="sample">${options.join('')}</select></label>`
}

export function overview(model, state) {
  const stage = $('#stage'), grid = $('#overview'), context = $('#context')
  const roots = model.tree.roots
  const atHome = !state.mode && !state.journey && !state.focus && !state.branch && !state.fit
  const show = atHome && roots.length > 1
  const path = state.branch || (state.focus && roots.map(branch).find(list => list.includes(state.focus)))
  const back = !state.journey && !state.mode && (path || state.fit)
  const title = back && path?.[0]
  const profile = model.tree.entry.device?.displayName
  context.hidden = !back && !model.worlds.slice(1).length && !profile
  context.innerHTML = `<div class="location">${back ? '<button data-do="home">'+icon('back')+'App Tree</button>' : ''}
    ${title ? `<button data-branch="${title.index}">${escape(title.title)}</button>` : ''}
    ${show ? `<strong>${model.screens.length} screens</strong>` : ''}</div>
    <span class="profile">${escape(profile || '')}</span>${samplePicker(model)}`
  grid.hidden = !show
  stage.classList.toggle('atHome',show)
  if (!show) return false
  $('#world').hidden = true
  $('#phones').replaceChildren()
  const gap = mobile() ? 28 : 24
  const inset = mobile() ? 24 : 30
  const space = stage.clientWidth - 2*inset
  const n = Math.min(roots.length, Math.max(1, Math.floor((space+gap)/(154+gap))))
  const target = mobile() ? Math.min(space*.82, stage.clientHeight*.365) : (space+gap)/n-gap
  const width = Math.max(132, Math.min(272, Math.floor(target)))
  grid.style.cssText = `--col:${width}px;--gap:${gap}px;--inset:${inset}px`
  grid.innerHTML = roots.map(s => column(s,width,s===model.tree.entry)).join('')
  return true
}
