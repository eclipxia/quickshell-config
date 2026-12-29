.pragma library

function moved(outputs, name, x, y) {
  return outputs.map(output => output.name === name ? Object.assign({}, output, { x: x, y: y }) : output);
}

function overlaps(a, b) {
  return a.x < b.x + b.width && a.x + a.width > b.x && a.y < b.y + b.height && a.y + a.height > b.y;
}

function adjacent(a, b) {
  return ((a.x + a.width === b.x || b.x + b.width === a.x) && a.y < b.y + b.height && b.y < a.y + a.height)
    || ((a.y + a.height === b.y || b.y + b.height === a.y) && a.x < b.x + b.width && b.x < a.x + a.width);
}

function valid(outputs) {
  if (!outputs.length) return false;
  for (let i = 0; i < outputs.length; i++)
    for (let j = i + 1; j < outputs.length; j++)
      if (overlaps(outputs[i], outputs[j])) return false;
  const reached = [outputs[0]];
  for (let index = 0; index < reached.length; index++) {
    for (const output of outputs)
      if (reached.indexOf(output) < 0 && adjacent(reached[index], output)) reached.push(output);
  }
  return reached.length === outputs.length;
}

function align(value, candidates, distance) {
  let result = value;
  let best = distance;
  for (const candidate of candidates) {
    if (Math.abs(candidate - value) <= best) { result = candidate; best = Math.abs(candidate - value); }
  }
  return Math.round(result);
}

function snap(outputs, name, x, y, distance) {
  const target = outputs.find(output => output.name === name);
  if (!target) return null;
  x = Math.round(x); y = Math.round(y);
  const candidates = [];
  for (const other of outputs) {
    if (other.name === name) continue;
    const alignedY = align(y, [other.y, other.y + other.height - target.height, other.y + (other.height - target.height) / 2], distance);
    const alignedX = align(x, [other.x, other.x + other.width - target.width, other.x + (other.width - target.width) / 2], distance);
    candidates.push({ x: other.x - target.width, y: alignedY });
    candidates.push({ x: other.x + other.width, y: alignedY });
    candidates.push({ x: alignedX, y: other.y - target.height });
    candidates.push({ x: alignedX, y: other.y + other.height });
  }
  const nearby = candidates.filter(candidate => Math.hypot(candidate.x - x, candidate.y - y) <= distance
    && valid(moved(outputs, name, candidate.x, candidate.y)));
  nearby.sort((a, b) => Math.hypot(a.x - x, a.y - y) - Math.hypot(b.x - x, b.y - y));
  const position = nearby[0] || { x: x, y: y };
  return { x: position.x, y: position.y, snapped: nearby.length > 0,
    valid: valid(moved(outputs, name, position.x, position.y)) };
}

function viewport(outputs, width, height) {
  if (!outputs.length) return { scale: 1, x: width / 2, y: height / 2 };
  const left = Math.min.apply(null, outputs.map(output => output.x));
  const top = Math.min.apply(null, outputs.map(output => output.y));
  const right = Math.max.apply(null, outputs.map(output => output.x + output.width));
  const bottom = Math.max.apply(null, outputs.map(output => output.y + output.height));
  const maxWidth = Math.max.apply(null, outputs.map(output => output.width));
  const maxHeight = Math.max.apply(null, outputs.map(output => output.height));
  const scale = Math.min((width - 20) / (right - left + maxWidth * 0.8), (height - 20) / (bottom - top + maxHeight * 1.2));
  return { scale: scale, x: (width - (right - left) * scale) / 2 - left * scale,
    y: (height - (bottom - top) * scale) / 2 - top * scale };
}
