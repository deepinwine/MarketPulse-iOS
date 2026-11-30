// Draws one instrument's K-line chart with ECharts, the way the web app's Quote page does. The native quote page
// hands over the server's Detail JSON and the chart options; this script reports the selected bar and the zoom.
(function () {
  'use strict';

  var bullishColor = '#ee5868';
  var bearishColor = '#00be88';
  var maColors = ['#eab657', '#e77bd0', '#5ea9f3', '#9f8bed', '#39bd9e', '#dc704f'];
  var shortKeys = [1, 2, 3, 4, 5].map(function (i) { return 'monitor_short' + i; });
  var longKeys = [1, 2, 3, 4, 5].map(function (i) { return 'monitor_long' + i; });
  var cleanFields = [['red_value', '主力进场', '#ef5364'], ['wash_value', '洗盘', '#00dc7d'],
    ['yellow_value', '主力拉高', '#eebc42'], ['blue_value', '出货', '#528af3']];
  var monitorMarks = [['bottom', '●底部结构', '#e65bd8'], ['top', '●顶部结构', '#20b681'], ['time', '时间', '#6295f7'],
    ['low', '▲低点', '#ef5364'], ['high', '▲高点', '#20b681']];
  var timeZoomId = 'quote-time';
  var candleSeriesId = 'quote-candles';

  var container = document.getElementById('chart');
  var chart = echarts.init(container);
  var times = [];
  var tickLabels = new Map();
  var zoom = { start: 0, end: 100 };
  var lastDetail = null;
  var stamps = new Map();

  function post(message) {
    if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.chart) {
      window.webkit.messageHandlers.chart.postMessage(message);
    }
  }

  function value(bar, key) {
    var raw = bar[key];
    return typeof raw === 'number' && isFinite(raw) ? raw : null;
  }

  function line(bars, key) {
    return bars.map(function (bar) { return value(bar, key); });
  }

  // "11/27 15:00" in Shanghai time, whatever offset the server's stamps carry.
  function tick(time) {
    if (!stamps.has(time)) {
      stamps.set(time, new Intl.DateTimeFormat('zh-CN', { timeZone: 'Asia/Shanghai', month: '2-digit', day: '2-digit',
        hour: '2-digit', minute: '2-digit', hourCycle: 'h23' }).format(new Date(time)));
    }
    return stamps.get(time);
  }

  function axisNumber(n) {
    if (Math.abs(n) >= 100000000) return (n / 100000000).toFixed(1) + '亿';
    if (Math.abs(n) >= 10000) return (n / 10000).toFixed(1) + '万';
    return Number(n.toPrecision(5)).toString();
  }

  function layout(options) {
    var top = options.priceHeight + 24;
    var panels = [];
    options.slots.forEach(function (slot, index) {
      if (slot === 'none') return;
      var height = slot === 'volume' || slot === 'amount' ? Math.round(options.panelHeight * 56 / 94) : options.panelHeight;
      panels.push({ slot: slot, index: index, top: top, height: height });
      top += height + 41;
    });
    return { panels: panels, height: top + 22 };
  }

  function render(detailText, optionsText) {
    var detail, options;
    try {
      detail = JSON.parse(detailText);
      options = JSON.parse(optionsText);
    } catch (error) {
      return;
    }
    var bars = detail.bars;
    if (!bars.length) return;

    var displayed = options.slots.filter(function (slot) { return slot !== 'none'; });
    var panelKeys = ['price'].concat(displayed);
    var panels = layout(options);
    var light = options.light;
    var color = light ? '#607083' : '#8b9aae';
    var grid = light ? '#e7edf1' : '#20303d';
    var maEnabled = options.mode === 'ma' || options.mode === 'both';
    var monitorEnabled = options.mode === 'monitor' || options.mode === 'both';

    times = bars.map(function (bar) { return bar.time; });
    tickLabels = new Map(times.map(function (time) { return [time, tick(time)]; }));

    var series = [{
      id: candleSeriesId, name: 'K 线', type: 'candlestick',
      data: bars.map(function (bar) { return [bar.open, bar.close, bar.low, bar.high]; }),
      itemStyle: {
        color: options.bullishStyle === 'hollow' ? 'transparent' : bullishColor, color0: bearishColor,
        borderColor: bullishColor, borderColor0: bearishColor
      }
    }];
    if (options.trigger && times.indexOf(options.trigger) >= 0) {
      series[0].markLine = { silent: true, symbol: 'none', data: [{ xAxis: options.trigger }], lineStyle: { color: '#0dbd9f' } };
    }
    if (maEnabled) {
      options.movingAverages.forEach(function (average) {
        series.push({ name: 'MA' + average.period, type: 'line', data: line(bars, 'ma' + average.period), symbol: 'none',
          lineStyle: { width: average.width, color: average.color } });
      });
    }
    if (monitorEnabled) {
      shortKeys.concat(longKeys).forEach(function (key, i) {
        series.push({ name: (i < 5 ? '短期' : '长期') + (i % 5 + 1), type: 'line', data: line(bars, key), symbol: 'none',
          lineStyle: { width: 1, color: i < 5 ? '#e65bd8' : '#ef5364' } });
      });
      monitorMarks.forEach(function (mark) {
        series.push({ name: mark[1], type: 'scatter', data: line(bars, 'monitor_' + mark[0]), symbolSize: 4,
          itemStyle: { color: mark[2] },
          label: { show: true, formatter: mark[1], position: mark[0] === 'low' || mark[0] === 'bottom' ? 'bottom' : 'top', color: mark[2], fontSize: 10 } });
      });
    }
    [[options.showTd9, 'TD9', 'td9_display', 7, 'circle'], [options.showTd13, 'TD13', 'td13_display', 20, 'diamond']].forEach(function (setup) {
      if (!setup[0]) return;
      var marks = [];
      bars.forEach(function (bar, i) {
        var count = bar[setup[2]];
        if (!count) return;
        var up = count > 0;
        var price = up ? bar.high : bar.low;
        if (price == null) return;
        var textColor = up ? '#ee5868' : '#00a477';
        var terminal = Math.abs(count) === (setup[2] === 'td9_display' ? 9 : 13);
        marks.push({ value: [times[i], price, count], itemStyle: { color: textColor },
          label: { show: true, formatter: String(Math.abs(count)) + (bar.confirmed ? '' : '·'), color: textColor,
            position: up ? 'top' : 'bottom', distance: setup[3], fontWeight: terminal ? 700 : 400, fontSize: terminal ? 12 : 10 } });
      });
      series.push({ name: setup[1], type: 'scatter', symbol: setup[4], symbolSize: 3, data: marks, labelLayout: { hideOverlap: true }, z: 9 });
    });

    ['volume', 'amount'].forEach(function (slot) {
      if (displayed.indexOf(slot) < 0) return;
      var index = panelKeys.indexOf(slot);
      series.push({ name: slot === 'volume' ? '成交量' : '成交额', type: 'bar', xAxisIndex: index, yAxisIndex: index,
        data: bars.map(function (bar) { return { value: bar[slot], itemStyle: { color: (bar.close ?? 0) >= (bar.open ?? 0) ? bullishColor : bearishColor } }; }) });
    });
    if (displayed.indexOf('rsi') >= 0) {
      var rsiIndex = panelKeys.indexOf('rsi');
      [6, 12, 24].forEach(function (n, i) {
        series.push({ name: 'RSI' + n, type: 'line', xAxisIndex: rsiIndex, yAxisIndex: rsiIndex, data: line(bars, 'rsi' + n), symbol: 'none',
          lineStyle: { width: 1, color: maColors[i] } });
      });
    }
    ['macd', 'standardMacd'].forEach(function (slot) {
      if (displayed.indexOf(slot) < 0) return;
      var index = panelKeys.indexOf(slot);
      var prefix = 'macd_' + (slot === 'standardMacd' ? 'standard_' : '');
      var hist = line(bars, prefix + (slot === 'standardMacd' ? 'hist' : 'hist_value'));
      series.push({ name: 'MACD', type: 'bar', xAxisIndex: index, yAxisIndex: index,
        data: hist.map(function (v) { return { value: v, itemStyle: { color: (v ?? 0) >= 0 ? bullishColor : bearishColor } }; }) });
      [line(bars, prefix + 'diff'), line(bars, prefix + 'dea')].forEach(function (data, i) {
        series.push({ name: i === 0 ? 'DIF' : 'DEA', type: 'line', xAxisIndex: index, yAxisIndex: index, data: data, symbol: 'none',
          lineStyle: { width: 1, color: maColors[i] } });
      });
      if (slot === 'macd') {
        [['macd_bottom', '底背离', '#eab657'], ['macd_top', '顶背离', '#33d7a6']].forEach(function (divergence) {
          var dea = line(bars, prefix + 'dea');
          series.push({ name: divergence[1], type: 'scatter', xAxisIndex: index, yAxisIndex: index,
            data: bars.map(function (bar, i) { return bar[divergence[0]] === true ? dea[i] : null; }), symbolSize: 5,
            itemStyle: { color: divergence[2] }, label: { show: true, formatter: divergence[1], position: 'top', color: divergence[2], fontSize: 10 } });
        });
      }
    });
    if (displayed.indexOf('clean') >= 0) {
      var cleanIndex = panelKeys.indexOf('clean');
      cleanFields.forEach(function (field) {
        series.push({ name: field[1], type: 'bar', xAxisIndex: cleanIndex, yAxisIndex: cleanIndex, barWidth: '64%', barGap: '-100%',
          data: line(bars, field[0]), itemStyle: { color: field[2] } });
      });
    }
    if (displayed.indexOf('mos') >= 0) {
      var mosIndex = panelKeys.indexOf('mos');
      [['绿色区域', '#00dc7d', -1], ['紫色区域', '#7d5064', 1]].forEach(function (zone) {
        [-1, 1].forEach(function (side) {
          series.push({ name: zone[0], type: 'line', xAxisIndex: mosIndex, yAxisIndex: mosIndex, symbol: 'none', lineStyle: { opacity: 0 },
            data: bars.map(function (bar) { return bar.d === null ? null : Math.sign(bar.d) === zone[2] ? 50 + side * 50 * Math.abs(bar.d) : 50; }),
            areaStyle: { origin: 50, color: zone[1], opacity: 0.85 } });
        });
      });
    }

    var grids = [{ left: 8, right: 17, top: 14, height: options.priceHeight }]
      .concat(panels.panels.map(function (panel) { return { left: 8, right: 17, top: panel.top + 27, height: panel.height }; }));
    // Changing the overlays keeps the user's zoom; a new instrument or period starts at the latest 60 bars.
    var initialZoom = lastDetail === detailText ? zoom : { start: Math.max(0, 100 - 6000 / bars.length), end: 100 };
    lastDetail = detailText;
    zoom = { start: initialZoom.start, end: initialZoom.end };
    container.style.height = panels.height + 'px';

    chart.setOption({
      animation: false,
      grid: grids,
      axisPointer: { link: [{ xAxisIndex: 'all' }], triggerOn: 'click' },
      tooltip: { trigger: 'axis', showContent: false, axisPointer: { type: 'cross', label: { show: false } } },
      xAxis: panelKeys.map(function (_, i) {
        return { type: 'category', gridIndex: i, data: times, axisTick: { show: false }, axisLine: { lineStyle: { color: grid } },
          axisLabel: { show: i === panelKeys.length - 1, color: color, hideOverlap: true, fontSize: 10,
            formatter: function (time) { return tickLabels.get(time) || ''; } } };
      }),
      yAxis: panelKeys.map(function (key, i) {
        var axis = { type: 'value', gridIndex: i, scale: key === 'price' || key === 'mos', splitNumber: key === 'price' ? 4 : 2,
          axisLabel: { inside: true, margin: 4, color: color, fontSize: 10, formatter: axisNumber },
          splitLine: { lineStyle: { color: grid } } };
        if (key === 'rsi') { axis.min = 0; axis.max = 100; }
        return axis;
      }),
      dataZoom: [{ id: timeZoomId, type: 'inside', xAxisIndex: panelKeys.map(function (_, i) { return i; }),
        start: zoom.start, end: zoom.end, zoomOnMouseWheel: 'ctrl', moveOnMouseMove: true, preventDefaultMouseMove: false }],
      series: series
    }, true);
    chart.resize();
    post({ type: 'zoom', start: zoom.start, end: zoom.end });
  }

  function pan(direction) {
    if (direction === -1 ? zoom.start < 0.00001 : zoom.end > 99.99999) return;
    var width = zoom.end - zoom.start;
    var start = Math.min(100 - width, Math.max(0, zoom.start + direction * width / 4));
    chart.dispatchAction({ type: 'dataZoom', dataZoomId: timeZoomId, start: start, end: start + width });
  }

  function resetPointer() {
    chart.dispatchAction({ type: 'updateAxisPointer', currTrigger: 'leave' });
    post({ type: 'select', time: null });
  }

  chart.on('datazoom', function (event) {
    var change = event.batch ? event.batch[0] : event;
    if (typeof change.start === 'number' && typeof change.end === 'number') {
      zoom = { start: change.start, end: change.end };
      post({ type: 'zoom', start: zoom.start, end: zoom.end });
    }
  });
  chart.on('updateAxisPointer', function (event) {
    var axis = (event.axesInfo || []).find(function (info) { return info.axisDim === 'x'; });
    if (!axis) return;
    var time = typeof axis.value === 'number' ? times[axis.value] : axis.value;
    if (time && tickLabels.has(time)) post({ type: 'select', time: time });
  });
  window.addEventListener('resize', function () { chart.resize(); });

  window.MPChart = { render: render, pan: pan, resetPointer: resetPointer };
  post({ type: 'ready' });
})();
