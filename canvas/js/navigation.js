import { mobile } from './ui.js'
import { journeyPosition, visits } from './journey.js'

export function locationState(model,state,app) {
  const params = new URLSearchParams()
  if (app.value) params.set('app',app.value)
  if (model.profile) params.set('profile',model.profile.id)
  if (model.world && model.world !== model.worlds[0]) params.set('sample',model.world)
  if (state.branch) params.set('tab',state.branch.site.screenSiteId)
  if (state.region) params.set('states',state.region.site.screenSiteId)
  if (state.fit) params.set('fit','all')
  if (state.allUses) params.set('uses','all')
  if (state.journey) {
    params.set('journey',state.journey.id)
    if (state.path) params.set('path','1')
    if (state.timing) params.set('timing','1')
    if (state.focus || state.fit) params.set('step',journeyPosition(state).index + 1)
  }
  if (state.mode === 'compare') {
    for (const [k,v] of state.compareParams) params.set(k,v)
    params.set('compare','1')
  }
  if (state.focus && !state.journey) {
    params.set('screen',state.focus.site.screenSiteId)
    if (state.focus.ref.stateId) params.set('state',state.focus.ref.stateId)
  }
  if (state.mode && state.mode !== 'compare') params.set('view',state.mode)
  if (state.selected) params.set('issue',state.selected.number)
  if (state.component) params.set('component',state.component.name)
  if (model.appearance === 'dark') params.set('theme','dark')
  if (document.documentElement.classList.contains('dark')) params.set('desk','dark')
  const search = params.size ? '?'+params : ''
  if (location.search !== search) history.replaceState(null,'',location.pathname+search)
}

export function restore(params,model,state,focusInspection) {
  const root = [...model.tree.roots,...model.tree.previews].find(s => s.site.screenSiteId === params.get('tab'))
  if (root) state.branch = root
  const region = model.screens.find(s => s.site.screenSiteId === params.get('states'))
  if (region) {
    state.region = region
    state.expanded = new Set([region, ...region.states])
  }
  state.fit = params.has('fit')
  state.allUses = params.get('uses') === 'all'
  const targets = params.get('view') === 'redline' ? model.inspections : model.screens
  state.focus = targets.find(s => s.site.screenSiteId === params.get('screen') &&
    (!params.has('state') || s.ref.stateId === params.get('state')))
  const journey = model.journeys.find(j => j.id === params.get('journey'))
  if (params.get('compare') === '1' && model.comparison?.available) {
    state.mode = 'compare'
    state.compareParams = new URLSearchParams([...params].filter(([key]) => key.startsWith('compare')))
    return
  }
  if (journey) {
    state.journey = journey
    state.path = params.has('path')
    state.timing = params.has('timing')
    const steps = visits(state)
    const number = Number(params.get('step'))
    // Older copied URLs paired a zero-based capture index with its screen ID.
    const capture = params.has('step') && journey.stops[number]
    if (capture && params.get('screen') === capture.frame.site.screenSiteId) {
      state.step = capture.index
      if (!steps.some(s => s.index === state.step)) state.timing = true
    } else state.step = (steps[number-1] || steps[0]).index
    state.focus = !state.fit && (params.has('step') || mobile()) ? journey.stops[state.step].frame : null
  }
  if (params.get('view') === 'components') {
    state.journey = null
    state.mode = 'components'
    state.component = model.components.find(c => c.name === params.get('component')) || model.components[0]
    if (!state.component?.instances.has(state.focus) && !state.component?.sites.has(state.focus?.site.screenSiteId)) state.focus = null
  } else if (params.get('view') === 'redline') {
    state.mode = 'redline'
    state.selected = model.issues[Number(params.get('issue'))-1]
    if (state.selected) focusInspection(state.selected.screen)
  }
}
