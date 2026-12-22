// Форматируем числа для русскоязычного интерфейса.
const $ = (s) => document.querySelector(s);
const number = (n) => n.toLocaleString("ru-RU", { maximumFractionDigits: 2 });
const dateText = (d) => d.split("-").reverse().join(".");
const rate = (a, b) => (b ? (100 * a) / b : null);
const percent = (n) => (n === null ? "—" : number(n) + " %");

// Координаты точек вычисляются по дате и величине показателя. SVG строится без внешних библиотек.
function chart(el, rows, delayed) {
  const w = el.clientWidth,
    h = el.clientHeight;
  const data = rows.map(([d, p, a, b]) => (delayed ? [rate(b, a)] : [p, a]));
  const max = data.reduce((m, pair) => Math.max(m, ...pair), 0) || 1;
  const unit = Math.pow(10, Math.floor(Math.log10(max / 4)));
  const top = Math.ceil(max / 4 / unit) * unit * 4;
  const tick = (v) =>
    v >= 1e9
      ? number(v / 1e9) + " млрд"
      : v >= 1e6
        ? number(v / 1e6) + " млн"
        : v > 0 && v < 0.01
          ? v.toExponential(1)
          : number(v);
  const left = Math.max(
    36,
    ...[1, 2, 3, 4].map((i) => tick((top * i) / 4).length * 7 + 11),
  );
  const width = w - left - 19,
    bottom = h - 29,
    step = width / rows.length;
  const x = (i) => left + step * (i + 0.5),
    y = (v) => bottom - (v * (bottom - 13)) / top;
  let svg =
    '<svg width="100%" height="100%" aria-hidden="true"><defs><linearGradient id="wash" x1="0" x2="0" y1="0" y2="1"><stop stop-color="#4079cb" stop-opacity=".22"/><stop offset="1" stop-color="#4079cb" stop-opacity=".01"/></linearGradient></defs>';
  function label(px, py, t, anchor = "middle") {
    return (
      '<text x="' +
      px +
      '" y="' +
      py +
      '" font-size="12" fill="#586778" text-anchor="' +
      anchor +
      '">' +
      t +
      "</text>"
    );
  }
  for (let i = 0; i < 5; i++) {
    const v = (i * top) / 4;
    svg +=
      '<path stroke="#e4ebf1" d="M' +
      left +
      " " +
      y(v) +
      "h" +
      width +
      '"/>' +
      label(left - 8, y(v) + 4, tick(v), "end");
  }
  const stride = Math.max(1, Math.ceil((rows.length * 49) / width));
  rows.forEach(([d], i) => {
    if (i % stride === 0) svg += label(x(i), h - 6, dateText(d).slice(0, 5));
  });
  if (delayed) {
    const bar = Math.min(36, Math.max(1, step * 0.57));
    data.forEach(([v], i) => {
      if (v !== null)
        svg +=
          '<rect x="' +
          (x(i) - bar / 2) +
          '" y="' +
          y(v) +
          '" height="' +
          (bottom - y(v)) +
          '" width="' +
          bar +
          '" rx="3" fill="#c27039"/>';
    });
  } else {
    const line = (k) => data.map((r, i) => x(i) + "," + y(r[k])).join(" ");
    svg +=
      '<polygon points="' +
      x(0) +
      "," +
      bottom +
      " " +
      line(1) +
      " " +
      x(data.length - 1) +
      "," +
      bottom +
      '" fill="url(#wash)"/>';
    svg +=
      '<polyline points="' +
      line(0) +
      '" fill="none" stroke="#788697" stroke-width="2.3" stroke-dasharray="6 4"/><polyline points="' +
      line(1) +
      '" fill="none" stroke="#275daf" stroke-linejoin="round" stroke-width="3"/>';
    if (data.length < 45)
      data.forEach(([p, a], i) => {
        if (data.length === 1)
          svg +=
            '<circle cx="' +
            x(i) +
            '" cy="' +
            y(p) +
            '" r="5" fill="#788697"/>';
        svg +=
          '<circle cx="' +
          x(i) +
          '" cy="' +
          y(a) +
          '" r="4" fill="#275daf" stroke="white" stroke-width="1.5"/>';
      });
  }
  el.innerHTML = svg + '</svg><div class="tip" hidden></div>';
  const tip = el.lastElementChild;
  el.onpointermove = (e) => {
    const i = Math.min(
      rows.length - 1,
      Math.max(
        0,
        Math.floor((e.clientX - el.getBoundingClientRect().left - left) / step),
      ),
    );
    const [d, p, a, b] = rows[i];
    tip.textContent =
      dateText(d) +
      "\n" +
      (delayed
        ? "С задержкой: " + number(b) + " т · " + percent(rate(b, a))
        : "План: " + number(p) + "\nОтгружено: " + number(a));
    tip.hidden = false;
    tip.style.left =
      Math.max(
        0,
        Math.min(
          w - tip.offsetWidth,
          x(i) + (x(i) > w / 2 ? -tip.offsetWidth - 8 : 8),
        ),
      ) + "px";
  };
  el.onpointerleave = () => (tip.hidden = true);
}

async function render() {
  const response = await fetch("/data" + location.search);
  if (!response.ok) throw Error(await response.text());
  const { name, rows, totals, start, end } = await response.json();
  $(".source span").textContent = name;
  $("[name=start]").value = start;
  $("[name=end]").value = end;
  if (!rows.length) {
    $(".empty").hidden = false;
    return;
  }
  $("#results").hidden = false;
  $("#count").textContent = rows.length;
  $("#export").hidden = false;
  $("#export").onclick = (e) => {
    e.preventDefault();
    exportFile(rows, totals).catch(showError);
  };
  document.querySelectorAll(".value").forEach((el, i) => {
    const value = totals[i];
    el.innerHTML =
      value === null
        ? "—"
        : number(value) +
          " <small>" +
          ([2, 4].includes(i) ? "%" : "т") +
          "</small>";
    if (el.textContent.length > 14) el.style.fontSize = "19px";
  });
  // Показываем по десять дат, все строки остаются доступны в выгрузке.
  let first = 0;
  function show() {
    $("tbody").innerHTML = rows
      .slice(first, first + 10)
      .map(
        ([d, p, a, b]) =>
          "<tr><td>" +
          dateText(d) +
          "</td><td>" +
          number(p) +
          "</td><td>" +
          number(a) +
          '</td><td><b class="' +
          (a < p ? "low" : "") +
          '">' +
          percent(rate(a, p)) +
          "</b></td><td>" +
          number(b) +
          "</td><td>" +
          percent(rate(b, a)) +
          "</td></tr>",
      )
      .join("");
    $("#range").textContent =
      first +
      1 +
      "–" +
      Math.min(first + 10, rows.length) +
      " из " +
      rows.length;
    $("#back").disabled = first === 0;
    $("#next").disabled = first + 10 >= rows.length;
  }
  $("#back").onclick = () => {
    first -= 10;
    show();
  };
  $("#next").onclick = () => {
    first += 10;
    show();
  };
  show();
  new ResizeObserver(() => chart($("#shipments"), rows, false)).observe(
    $("#shipments"),
  );
  new ResizeObserver(() => chart($("#delayed"), rows, true)).observe(
    $("#delayed"),
  );
}

function showError(error) {
  $("dialog").close();
  const msg = $("[role=alert]");
  msg.hidden = false;
  msg.textContent = error.message + " ";
  const close = document.createElement("a");
  close.href = "/";
  close.textContent = "Закрыть";
  msg.append(close);
}

// ExcelJS читает только первый лист. Проверка значений выполняется на Pascal.
async function prepareFile(file) {
  if (file.size > 8 * 1024 * 1024) throw Error("Размер файла превышает 8 МБ.");
  const bytes = await file.arrayBuffer();
  const name = file.name;
  if (/\.csv$/i.test(name)) {
    let csv;
    try {
      csv = new TextDecoder("utf-8", { fatal: true }).decode(bytes);
    } catch {
      csv = new TextDecoder("windows-1251").decode(bytes);
    }
    return { name, csv };
  }
  if (!/\.xlsx$/i.test(name)) throw Error("Выберите XLSX или CSV.");
  const book = new ExcelJS.Workbook();
  try {
    await book.xlsx.load(bytes);
  } catch {
    throw Error("Не удалось открыть книгу Excel. Проверьте формат XLSX.");
  }
  const sheet = book.worksheets[0];
  if (!sheet) throw Error("В книге нет листов.");
  if (sheet.rowCount > 10001) throw Error("Допустимо до 10 000 строк.");
  const rows = [];
  for (let i = 1; i <= sheet.rowCount; i++) {
    const r = sheet.getRow(i);
    if (!r.hasValues) {
      rows.push([]);
      continue;
    }
    if (r.cellCount > 4)
      throw Error("Строка " + i + ": требуется четыре столбца.");
    const values = [];
    for (let j = 1; j <= 4; j++) {
      const v = r.getCell(j).value;
      if (v instanceof Date) values.push(v.toISOString().slice(0, 10));
      else if (v === null) values.push("");
      else if (typeof v === "number" || typeof v === "string")
        values.push(String(v).trim());
      else
        throw Error(
          "Строка " + i + ": используйте обычные значения без формул.",
        );
    }
    rows.push(values);
  }
  return { name, rows };
}

async function submitData(event) {
  event.preventDefault();
  const form = event.currentTarget;
  const btn = form.querySelector("button");
  btn.disabled = true;
  const label = btn.textContent;
  btn.textContent = "Загрузка…";
  try {
    const demo = form.id === "reset";
    const payload = demo
      ? {}
      : await prepareFile(form.querySelector("input").files[0]);
    const response = await fetch(demo ? "/demo" : "/import", {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-FuelDesk": "1" },
      body: JSON.stringify(payload),
    });
    if (!response.ok) throw Error(await response.text());
    location.assign("/");
  } catch (err) {
    showError(err);
  } finally {
    btn.disabled = false;
    btn.textContent = label;
  }
}

// В отчёт входят все отобранные дни, даже если на экране только одна страница.
async function exportFile(rows, totals) {
  const book = new ExcelJS.Workbook();
  const sheet = book.addWorksheet("Показатели", {
    views: [{ state: "frozen", ySplit: 1 }],
  });
  sheet.addRow([
    "Дата",
    "План, т",
    "Факт, т",
    "Выполнение, %",
    "С задержкой, т",
    "Доля с задержкой, %",
  ]);
  const ratio = (n, d) => (d ? Math.round((n * 10000) / d) / 100 : null);
  rows.forEach(([day, p, a, b]) =>
    sheet.addRow([day, p, a, ratio(a, p), b, ratio(b, a)]),
  );
  sheet.addRow(["Итого", ...totals]);
  sheet.columns.forEach((c) => (c.width = 20));
  for (const n of [1, sheet.rowCount]) {
    sheet.getRow(n).eachCell((c) => {
      c.font = { bold: true, color: { argb: "FFFFFFFF" } };
      c.fill = {
        type: "pattern",
        pattern: "solid",
        fgColor: { argb: "FF2456A2" },
      };
    });
  }
  const bytes = await book.xlsx.writeBuffer();
  const a = document.createElement("a");
  a.href = URL.createObjectURL(
    new Blob([bytes], {
      type: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
    }),
  );
  a.download = "report.xlsx";
  a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 30000);
}
$("#upload").onsubmit = submitData;
$("#reset").onsubmit = submitData;
render().catch(showError);
