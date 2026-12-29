.pragma library

function clamp(value, minimum, maximum) {
  const number = Number(value);
  if (!Number.isFinite(number)) {
    return minimum;
  }

  return Math.max(minimum, Math.min(maximum, number));
}

function percent(value) {
  return Math.round(clamp(value, 0, 1) * 100) + "%";
}

function mediaTitle(media) {
  if (!media || !media.ready) {
    return "";
  }

  if (media.artist && media.title) {
    return media.artist + " - " + media.title;
  }

  return media.title || media.artist || media.player || "Playing";
}

function shorten(value, maximumLength) {
  const text = String(value || "");
  if (text.length <= maximumLength) {
    return text;
  }

  return text.slice(0, Math.max(0, maximumLength - 1)) + "…";
}
