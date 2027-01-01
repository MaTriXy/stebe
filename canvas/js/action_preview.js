// Each outcome belongs to one native control instance in this build. Never
// substitute the destination's default sample for the selected record.
import { $, escape as e } from './ui.js'

export function bindActionPreview(model, focus, params) {
  const sources = model.screens.map(screen => ({
    screen, actions: (screen.boxes?.elements || []).filter(item => item.actionPreview)
  })).filter(source => source.actions.length)
  const button = $('#actions')
  button.hidden = !sources.length
  if (!sources.length) return
  const dialog = $('#actionPreview')
  let index = Math.max(0, sources.findIndex(s => s.screen === focus))
  function show(selected) {
    const { screen, actions } = sources[index]
    const chosen = actions[selected] || actions[0]
    const options = sources.map(({screen: s},i) => new Option(s.title,i,i===index,i===index).outerHTML)
    const variants = [{image:chosen.actionPreview, title:chosen.reprojected ? 'Updated data' : 'After the action'}]
    for (const result of chosen.relatedPreviews || []) {
      const destination = model.screens.find(s => s.site.screenSiteId === result.site)
      if (destination) variants.push({image:result.image, title:destination.title})
    }
    if (chosen.followUpImage) variants.push({image:chosen.followUpImage, title:chosen.followUpName})
    const result = Math.max(0,variants.findIndex(v => v.title === params.get('result')))
    const resultPicker = variants.length === 1 ? e(variants[0].title) : '<select aria-label="Show result in">' +
      variants.map((v,i)=>new Option(v.title,i,i===result,i===result).outerHTML).join('') + '</select>'
    const targets = actions.map((item, i) => {
      const r = item.framePt
      const label = screen.boxes.elements.find(b => b.renderedText && !b.scrollStepIndex &&
        b.framePt.x >= r.x-1 && b.framePt.x < r.x+r.width && b.framePt.y >= r.y-1 && b.framePt.y < r.y+r.height)
      const title = label?.renderedText || 'Action ' + (i+1)
      return `<button data-index="${i}" aria-pressed="${item === chosen}" aria-label="${e(title)}" title="${e(title)}"
        style="left:${r.x/screen.width*100}%;top:${r.y/screen.height*100}%;width:${r.width/screen.width*100}%;height:${r.height/screen.height*100}%"></button>`
    }).join('')
    dialog.innerHTML = `<div class="action-head"><strong>Actions</strong>
      <select aria-label="Screen">${options.join('')}</select>
      <button data-close>Close</button></div>
      <div class="action-pair">
        <section><strong>Choose a highlighted control</strong><div><img src="${e(screen.image)}" alt="${e(screen.title)}">${targets}</div></section>
        <section><strong>${resultPicker}</strong><div><img src="${e(screen.asset(variants[result].image))}" alt="Native result"></div></section>
      </div>`
    dialog.querySelector('select').selectedIndex = index
    dialog.querySelector('select').onchange = event => { index = Number(event.target.value); show(0) }
    const url = new URL(location.href)
    url.searchParams.set('screen', screen.site.screenSiteId)
    url.searchParams.set('action', actions.indexOf(chosen))
    if (result) url.searchParams.set('result',variants[result].title)
    else url.searchParams.delete('result')
    const picker = dialog.querySelector('select[aria-label="Show result in"]')
    if (picker) picker.onchange = event => {
      params.set('result',variants[Number(event.target.value)].title)
      show(actions.indexOf(chosen))
    }
    history.replaceState(null,'',url)
    if (!dialog.open) dialog.showModal()
  }
  dialog.onclick = event => {
    const target = event.target.closest('button')
    if (!target) return
    if (target.hasAttribute('data-close')) dialog.close()
    else { show(Number(target.dataset.index)); if (matchMedia('(max-width:650px)').matches) dialog.querySelector('section:last-child').scrollIntoView({inline:'center',block:'nearest'}) }
  }
  dialog.onclose = () => {
    const url = new URL(location.href)
    url.searchParams.delete('action')
    url.searchParams.delete('result')
    history.replaceState(null,'',url)
  }
  button.onclick = () => show(0)
  if (params.has('action')) show(Number(params.get('action')))
}
