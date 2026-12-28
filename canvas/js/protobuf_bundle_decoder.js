import { ApplicationScreenGraph, LayoutAuditReport, RenderedScreenElementBoxes,
  SampleDataScenarioManifest, ScreenGeometryIndex } from './bundle_schema.js'

const utf8 = new TextDecoder('utf-8', { fatal: true })

// Length-delimited messages have their own bounded view. Truncated geometry
// must never silently become a valid audit containing zero findings.
function decode(schema, bytes) {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.length)
  let pos = 0
  function take(n) {
    const start = pos
    pos += n
    if (pos > bytes.length) throw Error('Truncated Protobuf field')
    return start
  }
  function varint() {
    let n = 0
    for (let shift = 0; shift < 70; shift += 7) {
      const b = view.getUint8(take(1))
      n += (b & 127) * 2 ** shift
      if (b < 128) return n
    }
    throw Error('Invalid Protobuf varint')
  }
  const result = {}
  for (const [key, type, repeated] of Object.values(schema)) {
    if (repeated) result[key] = []
    else if (Array.isArray(type)) result[key] = type[0]
    else if (typeof type === 'object') result[key] = null
    else result[key] = type === 'string' ? '' : type === 'bool' ? false : 0
  }
  while (pos < bytes.length) {
    const tag = varint(), wire = tag & 7
    const field = schema[tag >>> 3]
    if (!field) {
      if (wire === 0) varint()
      else if (wire === 1) take(8)
      else if (wire === 2) take(varint())
      else if (wire === 5) take(4)
      else throw Error('Unsupported Protobuf wire type')
      continue
    }
    const [key, type, repeated] = field
    const nested = typeof type === 'object' && !Array.isArray(type)
    const expected = nested || type === 'string' ? 2 : type === 'double' ? 1 : 0
    if (wire !== expected) throw Error('Invalid Protobuf field ' + key)
    let value
    if (wire === 2) {
      const start = take(varint())
      const data = bytes.subarray(start, pos)
      value = nested ? decode(type, data) : utf8.decode(data)
    } else if (wire === 1) {
      value = view.getFloat64(take(8), true)
    } else {
      value = varint()
      if (type === 'bool') value = value !== 0
      if (Array.isArray(type)) value = type[value] ?? value
    }
    if (repeated) result[key].push(value)
    else result[key] = value
  }
  return result
}

export const decodeApplicationScreenGraph = data => decode(ApplicationScreenGraph, new Uint8Array(data))
export const decodeLayoutAuditReport = data => decode(LayoutAuditReport, new Uint8Array(data))
export const decodeSampleDataScenarioManifest = data => decode(SampleDataScenarioManifest, new Uint8Array(data))
export const decodeRenderedScreenElementBoxes = data => decode(RenderedScreenElementBoxes, new Uint8Array(data))
export const decodeScreenGeometryIndex = data => decode(ScreenGeometryIndex, new Uint8Array(data))
