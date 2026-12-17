// Pulsebeam console: graphite surfaces, one instrumentation accent and semantic status colours.
pub const css =
  "
:root{
  color-scheme:dark;
  --paper:#131416;--surface:#191b1e;--ink:#f1f0ec;--muted:#a6a8ad;--line:#303238;
  --night:#111214;--teal:#a6c7fb;--teal-hover:#c5d9ff;--ring:#a6c7fb;
  --tile:#242c3a;--neutral-bg:#27292e;--neutral:#c0c3cb;--ok-bg:#20312a;--ok:#84d6a7;
  --warn-bg:#372326;--warn:#ff9f9c;--paused-bg:#352d20;--paused:#edc27f;
  --tint:#242b37;--subtle:#1f2125;--edge:#666973;--highlight:#8897b3;
  --button-ink:#e2e5ed;--primary:#b4ccfa;--primary-hover:#d0dfff;--primary-ink:#141b27;
  --chart-bar:#a6c7fb;--radius:6px;--shadow:none;
}
*{box-sizing:border-box}
body{margin:0;background:var(--paper);color:var(--ink);font:.9375rem/1.5 system-ui,-apple-system,sans-serif}
a{color:var(--teal);text-underline-offset:.18em}
:focus-visible{outline:3px solid var(--ring);outline-offset:4px;border-radius:4px}
.pb-icon{inline-size:1.2em;block-size:1.2em;flex:none;vertical-align:-.23em}
.site-header{background:var(--night);color:var(--ink);border-block-end:1px solid var(--line)}
.shell{max-width:82rem;margin-inline:auto;padding-inline:clamp(1rem,4vw,2rem)}
.site-nav{display:flex;align-items:center;justify-content:space-between;gap:.5rem 1.3rem;min-height:3.7rem;flex-wrap:wrap;padding-block:.35rem}
.site-nav a{color:var(--muted);text-decoration:none;display:inline-flex;align-items:center;gap:.48rem;padding:.48rem .6rem;border-radius:5px;min-height:2.5rem;transition:background-color .16s ease}
.site-nav a:hover{background:var(--subtle);color:var(--ink)}
.site-nav a:focus-visible{outline-color:var(--ring)}
.site-nav .brand{margin-inline-end:auto;font-weight:760;letter-spacing:-.025em;font-size:1.08rem;padding-inline:.1rem .65rem;color:var(--ink)}
.brand-mark{display:grid;place-items:center;background:var(--primary);color:var(--primary-ink);border:0;border-radius:5px;width:1.85rem;height:1.85rem}
.site-links{display:flex;align-items:center;flex-wrap:wrap;gap:.2rem}
.skip-link{position:absolute;left:.6rem;top:.6rem;background:var(--surface);color:var(--ink);padding:.5rem .9rem;z-index:3;transform:translateY(-200%)}
.skip-link:focus{transform:translateY(0)}
.main-shell{padding-block:clamp(1.25rem,3vw,2.25rem);min-height:calc(100vh - 7.5rem)}
@keyframes arrive{from{opacity:.78;transform:translateY(5px)}to{opacity:1;transform:translateY(0)}}
.site-footer{color:var(--muted);border-block-start:1px solid var(--line);padding-block:1.25rem;font-size:.84rem}
h1,h2,h3,p{margin-block:0 .75rem}
h1{line-height:1.15;font-size:clamp(1.65rem,3vw,2.25rem);letter-spacing:-.035em;overflow-wrap:anywhere}
h2{font-size:1.18rem;line-height:1.25;letter-spacing:-.018em}
h3{font-size:1rem;line-height:1.35}
.lead,.muted,small{color:var(--muted)}
.lead{font-size:.9rem;max-width:72ch;margin-bottom:0}
.eyebrow{display:flex;align-items:center;gap:.45rem;color:var(--muted);font-weight:650;font-size:.69rem;letter-spacing:.10em;text-transform:uppercase;margin-bottom:.65rem}
.page-intro{display:flex;align-items:end;justify-content:space-between;gap:.8rem 1.5rem;flex-wrap:wrap;margin-bottom:1.3rem}
.page-intro>div{min-width:0}
.backlink{display:inline-flex;align-items:center;gap:.35rem;font-weight:650;font-size:.88rem;margin-bottom:.8rem}
.card,main>section{background:var(--surface);border:1px solid var(--line);border-radius:var(--radius);padding:clamp(.85rem,2vw,1.1rem);box-shadow:var(--shadow);margin-bottom:1rem;min-width:0}
.card-heading{display:flex;align-items:start;gap:.7rem;margin-bottom:.8rem}
.card-heading h2{margin-top:.12rem;margin-bottom:.16rem}
.card-heading p{margin:0;font-size:.86rem;color:var(--muted)}
.icon-tile{display:grid;place-items:center;width:2.2rem;height:2.2rem;border-radius:6px;background:var(--tile);color:var(--teal);flex:none}
.icon-tile .pb-icon{inline-size:1.05rem;block-size:1.05rem}
.card-grid,.metric-grid,.dashboard-grid{display:grid;gap:.85rem;margin-bottom:1rem}
.card-grid{grid-template-columns:1fr;list-style:none;padding:0;gap:0;background:var(--surface);border:1px solid var(--line);border-radius:var(--radius)}
.metric-grid{grid-template-columns:repeat(3,minmax(0,1fr))}
.dashboard-grid{grid-template-columns:repeat(2,minmax(0,1fr))}
.dashboard-grid>.card,.metric-grid>.card{margin:0}
.stats-title,.metric-label{color:var(--muted);font-size:.85rem;font-weight:650}
.metric-value{display:block;font-size:clamp(1.25rem,3vw,1.85rem);font-weight:740;letter-spacing:-.04em;line-height:1.2;margin:.3rem 0}
.metric-label{display:flex;align-items:center;gap:.4rem}
.metric-foot{margin:0;color:var(--muted);font-size:.82rem}
.num,.metric-value,.mono,time{font-variant-numeric:tabular-nums}
.catalog-summary{display:grid;grid-template-columns:repeat(5,minmax(0,1fr));gap:.65rem;margin:0 0 1.6rem}
.catalog-summary>div{min-width:0;padding:.7rem .8rem;background:var(--surface);border:1px solid var(--line);border-radius:6px;display:flex;align-items:center;justify-content:space-between;gap:.35rem;flex-wrap:wrap}
.catalog-summary strong{font-size:1.25rem;font-variant-numeric:tabular-nums}
.service-card{display:grid;grid-template-columns:auto minmax(0,1fr) auto;align-items:center;gap:.85rem;min-height:3.7rem;text-decoration:none;color:var(--ink);background:var(--surface);border:0;border-radius:0;padding:.7rem 1rem;transition:background-color .15s ease}
.service-name{display:block;font-size:1.05rem;font-weight:730;overflow-wrap:anywhere}
.service-card small{display:block;font-size:.81rem;margin-top:.2rem;overflow-wrap:anywhere}
.service-aside{display:flex;align-items:center;gap:.55rem;color:var(--muted)}
.service-card:hover{background:var(--subtle)}
.status{display:inline-flex;align-items:center;flex:none;gap:.38rem;border-radius:4px;background:var(--neutral-bg);color:var(--neutral);font-size:.76rem;line-height:1.2;font-weight:720;padding:.34rem .55rem;white-space:nowrap}
.status .pb-icon{inline-size:1.25em;block-size:1.25em}
.status-up{background:var(--ok-bg);color:var(--ok)}
.status-down{background:var(--warn-bg);color:var(--warn)}
.status-paused{background:var(--paused-bg);color:var(--paused)}
.service-meta{display:flex;align-items:center;flex-wrap:wrap;gap:.3rem .65rem}
.empty{color:var(--muted);margin:0;padding:.35rem 0}
.pager,.button-row{display:flex;flex-wrap:wrap;align-items:center;gap:.55rem}
.pager{margin-block:.8rem 1.15rem}
.button,button{display:inline-flex;align-items:center;justify-content:center;gap:.42rem;border:1px solid var(--edge);border-radius:5px;background:var(--subtle);color:var(--button-ink);padding:.48rem .75rem;min-height:2.45rem;font:650 .88rem/1.2 system-ui,sans-serif;text-decoration:none;cursor:pointer;transition:background-color .16s ease,border-color .16s ease,transform .16s ease}
.button:hover,button:hover{background:var(--tint);border-color:var(--highlight)}
.button:active,button:active{transform:translateY(1px)}
.button-primary,.form-panel button[type=submit]{background:var(--primary);border-color:var(--primary);color:var(--primary-ink)}
.button-primary:hover,.form-panel button[type=submit]:hover{background:var(--primary-hover);border-color:var(--primary-hover)}
.button-small{padding:.36rem .6rem;min-height:2.15rem;font-size:.78rem}
.segmented{margin:0;display:inline-flex;align-items:center;gap:.2rem;background:var(--subtle);border:1px solid var(--line);border-radius:6px;padding:.2rem}
.segmented a{text-decoration:none;color:var(--muted);font-weight:640;font-size:.82rem;padding:.36rem .62rem;border-radius:6px;white-space:nowrap}
.segmented a:hover{background:var(--tint)}
.segmented a[aria-current=page]{background:var(--surface);color:var(--teal);box-shadow:var(--shadow)}
.detail-columns{display:grid;grid-template-columns:minmax(0,1.1fr) minmax(0,1fr);gap:.9rem;align-items:start}
.table-wrap{overflow-x:auto}
.table-wrap:focus-visible{outline-offset:2px}
table{width:100%;border-collapse:collapse}
caption{text-align:left;font-weight:650;padding:.1rem 0 .55rem;color:var(--muted);font-size:.82rem}
th,td{padding:.55rem .48rem;text-align:left;border-bottom:1px solid var(--line);white-space:nowrap}
thead th{font-size:.72rem;text-transform:uppercase;letter-spacing:.06em;color:var(--muted);background:var(--subtle)}
tbody td,tbody th{font-size:.86rem}
tbody tr:hover{background:var(--subtle)}
tbody tr:last-child td,tbody tr:last-child th{border-bottom:0}
figure{margin:.35rem 0 .7rem}
figcaption{color:var(--muted);font-size:.8rem;margin-top:.25rem}
.health-chart{width:100%;display:block;max-height:14rem}
.health-grid{stroke:var(--line);stroke-width:1}
.health-bar{fill:var(--chart-bar);transform-box:fill-box;transform-origin:center bottom;animation:rise .35s ease-out both}
@keyframes rise{from{transform:scaleY(.2)}to{transform:scaleY(1)}}
.health-chart text{fill:var(--muted)}
form{margin:0}
.form-panel{max-width:38rem;margin-inline:auto}
.form-panel .card-heading{margin-bottom:1.1rem}
.form-error{display:flex;align-items:start;gap:.55rem;color:var(--warn);background:var(--warn-bg);border-radius:5px;padding:.7rem .85rem;margin-block:.7rem 1rem}
.form-error .pb-icon{margin-top:.15em}
.service-edit-trigger[hidden],.edit-fallback[hidden],[data-edit-close][hidden]{display:none}
.edit-fallback>div{margin-top:.8rem}
.edit-actions{margin-top:1rem}
.service-editor{width:min(42rem,calc(100% - 2rem));max-height:calc(100% - 2rem);overflow:auto;overscroll-behavior:contain;margin:auto;background:var(--surface);color:var(--ink);border:1px solid var(--line);border-radius:var(--radius);padding:clamp(1rem,4vw,1.65rem);box-shadow:0 15px 60px #0005}
.service-editor[open]{animation:arrive .18s ease-out both}
.service-editor::backdrop{background:#000a}
.service-editor button[type=submit]{background:var(--primary);border-color:var(--primary);color:var(--primary-ink)}
.service-editor button[type=submit]:hover{background:var(--primary-hover);border-color:var(--primary-hover)}
.field{display:grid;gap:.3rem;font-weight:640;font-size:.88rem;color:var(--ink);margin:0 0 .8rem}
input:not([type=hidden]):not([type=checkbox]),textarea{font:inherit;color:var(--ink);background:var(--surface);border:1px solid var(--edge);border-radius:5px;padding:.55rem .65rem;width:100%;min-width:0;max-width:36rem}
textarea{min-height:3.7rem;resize:vertical}
input[type=checkbox]{accent-color:var(--teal)}
.link-list,.alert-list{list-style:none;padding:0;margin:0}
.link-list>li+li,.alert-list>li+li{border-top:1px solid var(--line)}
.link-list a{display:flex;align-items:center;justify-content:space-between;gap:.5rem;text-decoration:none;color:var(--ink);padding:.65rem .35rem;border-radius:6px;font-weight:650;overflow-wrap:anywhere}
.link-list a:hover{background:var(--tint);color:var(--teal)}
.link-list .pb-icon{color:var(--teal)}
.alert-item{display:grid;grid-template-columns:auto minmax(0,1fr) auto;align-items:center;gap:.65rem;padding:.6rem 0}
.alert-icon{display:grid;place-items:center;border-radius:50%;inline-size:1.8rem;block-size:1.8rem;background:var(--neutral-bg);color:var(--neutral)}
.alert-icon.recovered{color:var(--ok);background:var(--ok-bg)}
.alert-icon.failed{color:var(--warn);background:var(--warn-bg)}
.alert-item small{display:block;margin-top:.08rem}
.alert-item p{margin:0;overflow-wrap:anywhere}
.comment{border-top:1px solid var(--line);padding-block:.65rem;margin-top:.5rem}.comment p{margin:.25rem 0 0;overflow-wrap:anywhere}.community-actions{display:flex;flex-wrap:wrap;gap:.55rem;align-items:start;margin-top:1rem}.community-actions form:first-child{flex-basis:100%}.community-actions textarea{display:block}
@media(max-width:58rem){.detail-columns{grid-template-columns:1fr}}
@media(max-width:42rem){
  .site-nav{display:grid;grid-template-columns:minmax(0,1fr) auto;gap:.2rem .65rem}
  .site-links{grid-column:1/-1;margin-inline-start:-.5rem}.site-nav a{min-height:2.75rem}
  .card-grid,.dashboard-grid{grid-template-columns:1fr}.catalog-summary{grid-template-columns:repeat(2,minmax(0,1fr))}
  .metric-grid{grid-template-columns:repeat(2,minmax(0,1fr))}.metric-grid .metric-card:last-child{grid-column:1/-1}
  .service-card{min-height:4.5rem;padding:.7rem .75rem;gap:.6rem}.service-aside>.pb-icon{display:none}
  .alert-item{grid-template-columns:auto minmax(0,1fr)}.alert-item form{grid-column:2}
}
@media(prefers-reduced-motion:reduce){
  *,*::before,*::after{animation:none!important;transition:none!important;scroll-behavior:auto!important}
}
/* Private monitoring: actionable state and measurements, rather than tiles. */
.status-stale{background:var(--paused-bg);color:var(--paused)}
.monitor-summary{display:grid;grid-template-columns:repeat(6,minmax(0,1fr));gap:0;margin:.6rem 0 1rem;border:1px solid var(--line);border-radius:var(--radius);overflow:hidden}
.monitor-count{padding:.65rem .65rem;background:var(--surface);border:0;border-inline-end:1px solid var(--line);border-radius:0;display:grid;justify-items:start;gap:.35rem}
.monitor-count strong{font-size:1.8rem;line-height:1;font-variant-numeric:tabular-nums}
.monitor-count.down strong{color:var(--warn)}
.monitor-count.stale strong,.monitor-count.unavailable strong{color:var(--paused)}
.monitor-order{font-size:.84rem}
.monitor-list{list-style:none;padding:0;margin:0;display:grid;gap:0}
.monitor-row{display:grid;grid-template-columns:minmax(12rem,1fr) minmax(0,1.5fr) auto;gap:1rem;align-items:center;padding:.75rem .8rem;border:0;border-block-end:1px solid var(--line);border-inline-start:2px solid transparent;border-radius:0;color:var(--ink);text-decoration:none}
.monitor-row:hover{background:var(--subtle);border-color:var(--highlight)}
.monitor-row.down,.monitor-detail.down{border-inline-start:2px solid var(--warn)}
.monitor-row.stale,.monitor-row.unavailable,.monitor-detail.stale,.monitor-detail.unavailable{border-inline-start:2px solid var(--paused)}
.monitor-primary{display:flex;align-items:center;gap:.45rem;flex-wrap:wrap;min-width:0}
.monitor-primary strong{overflow-wrap:anywhere;line-height:1.25}
.monitor-primary small{flex-basis:100%;line-height:1.35;overflow-wrap:anywhere}
.monitor-readouts,.monitor-kpis{display:grid;grid-template-columns:repeat(2,minmax(4rem,.5fr)) minmax(0,1fr);gap:.7rem;margin:0}
.monitor-readouts>div,.monitor-kpis>div{min-width:0}
.monitor-readouts dt,.monitor-kpis dt{font-size:.76rem;line-height:1.3;color:var(--muted);margin-bottom:.2rem}
.monitor-readouts dd,.monitor-kpis dd{font-size:.92rem;font-weight:700;font-variant-numeric:tabular-nums;margin:0;overflow-wrap:anywhere}
.monitor-readouts time{font-size:.8rem;font-weight:550;line-height:1.25;display:block}
.monitor-detail header{display:flex;justify-content:space-between;align-items:start;gap:.65rem;flex-wrap:wrap}
.monitor-note{font-size:.95rem;color:var(--muted)}
.monitor-detail .monitor-readouts{grid-template-columns:repeat(3,minmax(0,1fr));margin-block:.8rem}
.monitor-kpis{grid-template-columns:repeat(3,minmax(0,1fr));margin:.8rem 0}
.monitor-kpis>div{padding:.7rem .8rem;background:transparent;border-inline-start:1px solid var(--line)}
.monitor-kpis dd{font-size:clamp(1rem,2.2vw,1.65rem);letter-spacing:-.025em}
.monitor-trend{display:flex;gap:4px;min-height:1.4rem}
.trend-sample{flex:1;border-radius:3px;background:var(--ok);min-width:2px}
.trend-sample.down{background:var(--warn)}
.monitor-empty{text-align:center;padding:1.75rem 1rem;background:var(--subtle);border-radius:6px}
.monitor-empty p{color:var(--muted)}
@media(max-width:64rem){.monitor-summary{grid-template-columns:repeat(3,minmax(0,1fr))}.monitor-row{grid-template-columns:minmax(0,1fr) auto;gap:.6rem}.monitor-row .monitor-readouts{grid-row:2;grid-column:1/-1}.monitor-row>.pb-icon{grid-row:1;grid-column:2}.monitor-detail .monitor-readouts{grid-template-columns:repeat(3,minmax(0,1fr))}}
@media(max-width:35rem){.monitor-summary{grid-template-columns:repeat(2,minmax(0,1fr))}.monitor-row{padding:.65rem}.monitor-readouts{grid-template-columns:repeat(2,minmax(0,1fr))}.monitor-row .monitor-readouts>div:last-child{grid-column:1/-1}.monitor-detail .monitor-readouts{grid-template-columns:repeat(2,minmax(0,1fr))}.monitor-kpis{grid-template-columns:1fr}.monitor-kpis>div{padding:.5rem .65rem}}

/* Request configuration follows the chosen method, with usable HTML fallback. */
fieldset{min-width:0;border:1px solid var(--line);border-radius:5px;padding:.9rem;margin:1rem 0}
legend{font-weight:700;padding:0 .4rem}
.field select{font:inherit;color:var(--ink);background:var(--surface);border:1px solid var(--edge);border-radius:5px;padding:.55rem .65rem;width:100%;min-width:0;max-width:36rem}
fieldset label[hidden]{display:none}
fieldset label:has(input[type=checkbox]){font-size:.86rem;line-height:1.45;display:flex;align-items:flex-start;gap:.5rem;color:var(--ink)}
fieldset label[hidden]:has(input[type=checkbox]){display:none}
fieldset input[type=checkbox]{margin-top:.2rem;flex-shrink:0}
.method-chip{color:var(--muted);background:var(--subtle);border:1px solid var(--line);font:600 .74rem ui-monospace,monospace;padding:.1rem .4rem;border-radius:.3rem}
.monitor-endpoint{display:grid;gap:.25rem;margin-top:.9rem}
.monitor-endpoint span{font-size:.8rem;color:var(--muted)}
.monitor-endpoint code{overflow-wrap:anywhere;font-size:.86rem;color:var(--ink)}
.monitor-count.quiet strong{color:var(--muted)}
.monitor-count.quiet .status{background:var(--neutral-bg);color:var(--muted)}
.service-editor fieldset textarea{min-height:4.5rem}
[data-literal-help][hidden],[data-json-help][hidden]{display:none}
.validation-help{border-inline-start:3px solid var(--line);padding:.35rem .65rem;margin:.15rem 0 .85rem;font-size:.85rem;line-height:1.5;color:var(--muted)}
.validation-help code{overflow-wrap:anywhere;color:var(--ink)}

/* Console structure: flat panels with hairline rules, not floating cards. */
[hidden]{display:none!important}
.site-nav a[aria-current]{color:var(--ink);background:var(--subtle);box-shadow:inset 0 -2px var(--primary)}
.site-nav .brand{font-size:1.05rem;letter-spacing:-.02em}
.site-nav .brand-mark .pb-icon{width:1.15rem;height:1.15rem}
.site-links{gap:.3rem}
.site-links a{padding-inline:.8rem}
.card-grid>li+li{border-top:1px solid var(--line)}
.card-grid>li:first-child a{border-start-start-radius:var(--radius);border-start-end-radius:var(--radius)}
.card-grid>li:last-child a{border-end-start-radius:var(--radius);border-end-end-radius:var(--radius)}
.service-card .icon-tile{color:var(--muted);background:transparent;border:1px solid var(--line);width:1.9rem;height:1.9rem}
.service-name{font-size:.95rem;font-weight:650}
.catalog-summary,.metric-grid{gap:0;border:1px solid var(--line);border-radius:var(--radius);overflow:hidden;background:var(--surface)}
.catalog-summary>div,.metric-grid>.card{border:0;border-inline-end:1px solid var(--line);border-radius:0;background:transparent}
.catalog-summary>div:last-child,.metric-grid>.card:last-child,.monitor-count:last-child{border-inline-end:0}
.metric-grid>.card{padding:1rem}
.metric-value,.monitor-readouts dd,.monitor-count strong,.monitor-kpis dd{font-family:ui-monospace,SFMono-Regular,Consolas,monospace;letter-spacing:-.04em}
.metric-label,.monitor-readouts dt,.monitor-kpis dt,thead th{letter-spacing:.025em;font-size:.74rem}
.monitor-count{min-width:0}
.monitor-count strong{font-size:1.55rem}
.monitor-list{border-block-start:1px solid var(--line)}
.monitor-row:hover{background:var(--subtle)}
.monitor-row>.pb-icon{color:var(--muted)}
.monitor-row:last-child{min-width:0}
.monitor-list>li:last-child .monitor-row{border-block-end:0}
.monitor-primary small{font-size:.78rem}
.monitor-readouts dd{font-size:.86rem}
.monitor-readouts time{font-size:.77rem;letter-spacing:-.01em}
.monitor-kpis{gap:0;border:1px solid var(--line);border-radius:var(--radius)}
.monitor-kpis>div:first-child{border-inline-start:0}
.monitor-trend{gap:3px;min-height:1rem}
.trend-sample{border-radius:1px}
.monitor-empty{border:1px dashed var(--edge);background:transparent;text-align:left}
.form-panel,.service-editor{max-width:42rem}
.service-editor{border-color:var(--edge);box-shadow:0 14px 32px #0007}
.field input,.field select,.field textarea{max-width:none!important;background:var(--paper)!important}
.field textarea{font: .85rem/1.5 ui-monospace,SFMono-Regular,Consolas,monospace}
input[type=checkbox]{width:1.1rem;height:1.1rem}
.button,button{border-color:var(--edge);min-height:2.3rem}
.button-primary, .form-panel button[type=submit],.service-editor button[type=submit]{border-color:var(--primary)}
.icon-tile{background:var(--subtle);color:var(--teal);border:1px solid var(--line);border-radius:5px}
@media(max-width:64rem){
 .monitor-count{border-block-end:1px solid var(--line)}
 .monitor-count:nth-child(3n){border-inline-end:0}
 .monitor-count:nth-last-child(-n+3){border-block-end:0}
}
@media(max-width:42rem){
 .site-nav{display:flex;gap:.3rem;flex-wrap:wrap}
 .site-nav .brand{margin-inline-end:auto}
 .site-links{margin-inline-start:0;gap:.1rem}
 .site-links a{padding-inline:.45rem;font-size:.8rem}
 .catalog-summary>div{border-block-end:1px solid var(--line)}
 .catalog-summary>div:nth-child(2n){border-inline-end:0}
 .catalog-summary>div:last-child{border-block-end:0;grid-column:1/-1}
 .metric-grid>.card:nth-child(2){border-inline-end:0}
 .metric-grid>.card:last-child{border-block-start:1px solid var(--line)}
 .button,button{min-height:2.75rem}
}
@media(max-width:35rem){
 .monitor-count:nth-child(3n){border-inline-end:1px solid var(--line)}
 .monitor-count:nth-last-child(-n+3){border-block-end:1px solid var(--line)}
 .monitor-count:nth-child(2n){border-inline-end:0}
 .monitor-count:nth-last-child(-n+2){border-block-end:0}
 .monitor-kpis>div{border-inline-start:0;border-block-start:1px solid var(--line)}
 .monitor-kpis>div:first-child{border-block-start:0}
 .monitor-readouts dd{font-size:.83rem}
}

/* Private service inventory: one shared column header on desktop. */
.monitor-toolbar{display:flex;justify-content:space-between;align-items:baseline;flex-wrap:wrap;gap:.25rem 1rem;margin-block:1.1rem .35rem}
.monitor-toolbar h3,.monitor-toolbar p{margin:0}
.monitor-order .pb-icon{margin-inline-end:.25rem}
.monitor-columns{display:grid;grid-template-columns:minmax(10rem,1fr) minmax(7.5rem,.52fr) minmax(0,1.45fr) 1.15rem;align-items:center;gap:1rem;padding:.5rem .8rem .5rem calc(.8rem + 2px);background:var(--subtle);color:var(--muted);font-size:.72rem;font-weight:650;letter-spacing:.035em;border-radius:4px 4px 0 0}
.monitor-row{grid-template-columns:minmax(10rem,1fr) minmax(7.5rem,.52fr) minmax(0,1.45fr) 1.15rem;gap:1rem}
.monitor-primary{align-content:center}
.monitor-state{min-width:0}
.monitor-row .monitor-readouts dt{position:absolute;width:1px;height:1px;overflow:hidden;clip-path:inset(50%);white-space:nowrap}
.monitor-row .monitor-readouts{align-items:center}
.monitor-row .monitor-readouts dd{white-space:nowrap}
@media(max-width:64rem){
 .monitor-columns{display:none}
 .monitor-row{grid-template-columns:minmax(0,1fr) auto 1.15rem;gap:.5rem}
 .monitor-row .monitor-primary{grid-row:1;grid-column:1}
 .monitor-row .monitor-state{grid-row:1;grid-column:2}
 .monitor-row .monitor-readouts{grid-row:2;grid-column:1/-1;margin-top:.25rem}
 .monitor-row .monitor-readouts dt{position:static;width:auto;height:auto;overflow:visible;clip-path:none;white-space:normal}
 .monitor-row .monitor-readouts dd{white-space:normal}
 .monitor-row>.pb-icon{grid-row:1;grid-column:3}
}
@media(max-width:35rem){
 .monitor-row{grid-template-columns:minmax(0,1fr) auto}
 .monitor-row>.pb-icon{display:none}
}

/* Wide screens use paired scalar inputs. Long bodies and warnings stay full-width. */
.form-panel:has(select[name=request_method]),.service-editor:has(select[name=request_method]){max-width:52rem}
.service-editor:has(select[name=request_method]){width:min(52rem,calc(100% - 2rem))}
form:has(select[name=request_method]){display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:.55rem .85rem}
form:has(select[name=request_method])>*{grid-column:1/-1;min-width:0}
form:has(select[name=request_method])>label:has(input[name=status]),form:has(select[name=request_method])>label:has(input[name=interval]){grid-column:auto}
form:has(select[name=request_method])>br{display:none}
form:has(select[name=request_method]) .field{margin:0;gap:.28rem}
form:has(select[name=request_method])>fieldset{margin:.4rem 0;padding:.75rem .85rem}
form:has(select[name=request_method])>button[type=submit]{justify-self:start}
fieldset:has(select[name=request_method]){display:grid;grid-template-columns:repeat(2,minmax(0,1fr));gap:.65rem .85rem}
fieldset:has(select[name=request_method])>*{grid-column:1/-1;min-width:0}
fieldset:has(select[name=request_method])>label:has(select[name=request_method]),fieldset:has(select[name=request_method])>label:has(select[name=request_content_type]),fieldset:has(select[name=request_method])>label:has(select[name=expected_body_mode]){grid-column:auto}
fieldset:has(select[name=request_method]) .muted,.credential-panel .muted{font-size:.82rem;margin:0}
fieldset:has(select[name=request_method]) textarea{min-height:5rem}
.credential-panel .field{margin-block:.65rem!important}
.credential-panel .validation-help,.validation-help{margin-block:.25rem 0}
.credential-panel .form-error{margin-block:.5rem}
@media(max-width:35rem){
 form:has(select[name=request_method]),fieldset:has(select[name=request_method]){grid-template-columns:minmax(0,1fr)}
}

/* Authentication is an optional native disclosure, not a permanent form block. */
form:has(select[name=request_method]) .field :is(input,select,textarea){max-width:none}
.credential-options{border:1px solid var(--line);border-radius:5px;margin:.4rem 0;background:var(--surface);min-width:0}
.credential-options summary{cursor:pointer;padding:.75rem .85rem;display:flex;align-items:center;gap:.5rem;list-style:none;font-size:.87rem;font-weight:650}
.credential-options summary::-webkit-details-marker{display:none}
.credential-options summary::before{content:'+';font-size:1.12rem;color:var(--teal);inline-size:.85rem;flex:none}
.credential-options[open] summary::before{content:'−'}
.credential-options summary small{margin-inline-start:auto;font-weight:450;text-align:right}
.credential-options[open] summary{border-bottom:1px solid var(--line)}
.credential-options .credential-panel{border:0;padding:.25rem .85rem .85rem;margin:.4rem 0}
.credential-options legend{font-size:.72rem;color:var(--muted);font-weight:550;padding:0}
.catalog-order{font-size:.82rem;margin-bottom:.55rem}
.service-card{border-inline-start:2px solid transparent}
.service-card:has(.status-down){border-inline-start-color:var(--warn)}
"
