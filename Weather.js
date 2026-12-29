.pragma library

function number(value) {
  if (value === null || value === undefined || value === "") {
    return null;
  }

  const parsed = Number(value);
  return Number.isFinite(parsed) ? parsed : null;
}

function description(condition) {
  return String(condition && condition.weatherDesc && condition.weatherDesc[0]
    ? condition.weatherDesc[0].value || ""
    : "").replace(/\s+$/, "");
}

function windMetersPerSecond(condition) {
  const kilometersPerHour = number(condition ? condition.windspeedKmph : null);
  return kilometersPerHour === null ? null : kilometersPerHour / 3.6;
}

function hourAt(day, time) {
  const hours = day && Array.isArray(day.hourly) ? day.hourly : [];
  return hours.find(hour => String(hour.time) === time) || {};
}

function point(label, hour) {
  return {
    "label": label,
    "tempC": number(hour.tempC),
    "description": description(hour),
    "rainChance": number(hour.chanceofrain),
    "windMetersPerSecond": windMetersPerSecond(hour)
  };
}

function fromWttr(payload) {
  const current = payload && Array.isArray(payload.current_condition)
    ? payload.current_condition[0] || {}
    : {};
  const days = payload && Array.isArray(payload.weather) ? payload.weather : [];
  const today = days[0] || { "hourly": [] };

  return {
    "ready": true,
    "tempC": number(current.temp_C),
    "description": description(current),
    "feelsLikeC": number(current.FeelsLikeC),
    "humidity": number(current.humidity),
    "windMetersPerSecond": windMetersPerSecond(current),
    "today": [
      point("Morning", hourAt(today, "900")),
      point("Noon", hourAt(today, "1200")),
      point("Evening", hourAt(today, "1800")),
      point("Night", hourAt(today, "2100"))
    ],
    "days": days.slice(0, 3).map(day => {
      const rainValues = (Array.isArray(day.hourly) ? day.hourly : [])
        .map(hour => number(hour.chanceofrain))
        .filter(value => value !== null);
      const midday = hourAt(day, "1200");
      return {
        "date": day.date || "",
        "minC": number(day.mintempC),
        "maxC": number(day.maxtempC),
        "description": description(midday),
        "rainChance": rainValues.length > 0 ? Math.max.apply(null, rainValues) : null
      };
    })
  };
}
