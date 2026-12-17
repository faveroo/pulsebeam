const dark =
  "
  color-scheme:dark;
  --paper:#0e1a21;--surface:#17272f;--ink:#eef5f6;--muted:#adbec5;--line:#314650;
  --teal:#83deca;--ring:#83deca;--tile:#203c3c;
  --neutral-bg:#283943;--neutral:#c4d2d8;--ok-bg:#183d32;--ok:#a0e5c2;
  --warn-bg:#482927;--warn:#ffc2b7;--paused-bg:#43351e;--paused:#ffda92;
  --tint:#21403f;--subtle:#1d3039;--edge:#627c87;--highlight:#76b4a8;
  --button-ink:#d1eee8;--primary:#8ae2cf;--primary-hover:#a8efdf;--primary-ink:#102630;
  --chart-bar:#74d9bf;--shadow:0 2px 4px #0003,0 8px 24px #0002;
"

pub const css = "
:root{
  color-scheme:light;--paper:#f3f6f8;--surface:#fff;--ink:#152832;--muted:#526773;
  --line:#d9e3e8;--night:#102630;--teal:#006b60;--teal-hover:#00584f;
  --ok:#146046;--warn:#ab382f;--paused:#7e5416;--ring:#007c70;
  --tile:#e5f3ef;--neutral-bg:#edf1f4;--neutral:#435965;
  --ok-bg:#e4f3eb;--warn-bg:#fceae6;--paused-bg:#fff2d9;
  --tint:#e1efec;--subtle:#f3f7f8;--edge:#718990;--highlight:#6c928a;
  --button-ink:#17443f;--primary:var(--teal);--primary-hover:var(--teal-hover);--primary-ink:#fff;
  --chart-bar:#087b6d;
  --radius:14px;--shadow:0 2px 3px #10263008,0 8px 24px #10263007;
}
:root[data-theme=dark]{" <> dark <> "}
@media(prefers-color-scheme:dark){:root:not([data-theme]){" <> dark <> "}}
*{box-sizing:border-box}
body{margin:0;background:var(--paper);color:var(--ink);font:1rem/1.55 system-ui,-apple-system,sans-serif}
a{color:var(--teal);text-underline-offset:.18em}
:focus-visible{outline:3px solid var(--ring);outline-offset:4px;border-radius:4px}
.pb-icon{inline-size:1.2em;block-size:1.2em;flex:none;vertical-align:-.23em}
.site-header{background:var(--night);color:#fff;border-block-end:1px solid #26434d}
.shell{max-width:74rem;margin-inline:auto;padding-inline:clamp(1rem,4vw,2rem)}
.site-nav{display:flex;align-items:center;justify-content:space-between;gap:.5rem 1.3rem;min-height:4.35rem;flex-wrap:wrap;padding-block:.6rem}
.site-nav a{color:#eaf3f4;text-decoration:none;display:inline-flex;align-items:center;gap:.48rem;padding:.48rem .6rem;border-radius:8px;min-height:2.5rem;transition:background-color .16s ease}
.site-nav a:hover{background:#29434d}
.site-nav a:focus-visible{outline-color:#82e0cd}
.site-nav .brand{margin-inline-end:auto;font-weight:760;letter-spacing:-.025em;font-size:1.08rem;padding-inline:.1rem .65rem;color:#fff}
.brand-mark{display:grid;place-items:center;background:#0c574e;color:#c1f7e8;border:1px solid #31796a;border-radius:10px;width:2.25rem;height:2.25rem}
.site-links{display:flex;align-items:center;flex-wrap:wrap;gap:.2rem}
.theme-picker:not([hidden]){display:inline-flex;align-items:center;gap:.4rem}
.theme-picker label{font-size:.76rem;color:#c6d8df}
.theme-picker select{color-scheme:dark;background:#203944;color:#eef5f6;border:1px solid #728e99;border-radius:8px;font:inherit;font-size:.85rem;min-height:2.75rem;padding:.2rem .45rem}
.theme-picker select:focus-visible{outline-color:#82e0cd}
.skip-link{position:absolute;left:.6rem;top:.6rem;background:var(--surface);color:var(--ink);padding:.5rem .9rem;z-index:3;transform:translateY(-200%)}
.skip-link:focus{transform:translateY(0)}
.main-shell{padding-block:clamp(1.65rem,4vw,3.25rem);min-height:68vh;animation:arrive .24s ease-out both}
@keyframes arrive{from{opacity:.78;transform:translateY(5px)}to{opacity:1;transform:translateY(0)}}
.site-footer{color:var(--muted);border-block-start:1px solid var(--line);padding-block:1.25rem;font-size:.84rem}
h1,h2,h3,p{margin-block:0 .75rem}
h1{line-height:1.08;font-size:clamp(2rem,4.5vw,3.4rem);letter-spacing:-.055em;overflow-wrap:anywhere}
h2{font-size:1.18rem;line-height:1.25;letter-spacing:-.018em}
h3{font-size:1rem;line-height:1.35}
.lead,.muted,small{color:var(--muted)}
.lead{font-size:1.02rem;max-width:60ch;margin-bottom:0}
.eyebrow{display:flex;align-items:center;gap:.45rem;color:var(--teal);font-weight:720;font-size:.74rem;letter-spacing:.11em;text-transform:uppercase;margin-bottom:.65rem}
.page-intro{display:flex;align-items:end;justify-content:space-between;gap:.8rem 1.5rem;flex-wrap:wrap;margin-bottom:1.4rem}
.page-intro>div{min-width:0}
.backlink{display:inline-flex;align-items:center;gap:.35rem;font-weight:650;font-size:.88rem;margin-bottom:.8rem}
.card,main>section{background:var(--surface);border:1px solid var(--line);border-radius:var(--radius);padding:clamp(.88rem,2.25vw,1.45rem);box-shadow:var(--shadow);margin-bottom:1rem;min-width:0}
.card-heading{display:flex;align-items:start;gap:.7rem;margin-bottom:.8rem}
.card-heading h2{margin-top:.12rem;margin-bottom:.16rem}
.card-heading p{margin:0;font-size:.86rem;color:var(--muted)}
.icon-tile{display:grid;place-items:center;width:2.2rem;height:2.2rem;border-radius:9px;background:var(--tile);color:var(--teal);flex:none}
.icon-tile .pb-icon{inline-size:1.05rem;block-size:1.05rem}
.card-grid,.metric-grid,.dashboard-grid{display:grid;gap:.85rem;margin-bottom:1rem}
.card-grid{grid-template-columns:repeat(2,minmax(0,1fr));list-style:none;padding:0}
.metric-grid{grid-template-columns:repeat(3,minmax(0,1fr))}
.dashboard-grid{grid-template-columns:repeat(2,minmax(0,1fr))}
.dashboard-grid>.card,.metric-grid>.card{margin:0}
.stats-title,.metric-label{color:var(--muted);font-size:.85rem;font-weight:650}
.metric-value{display:block;font-size:clamp(1.25rem,3vw,2rem);font-weight:740;letter-spacing:-.04em;line-height:1.2;margin:.3rem 0}
.metric-label{display:flex;align-items:center;gap:.4rem}
.metric-foot{margin:0;color:var(--muted);font-size:.82rem}
.num,.metric-value,.mono,time{font-variant-numeric:tabular-nums}
.catalog-summary{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));gap:.65rem;margin:0 0 1.6rem}
.catalog-summary>div{min-width:0;padding:.7rem .8rem;background:var(--surface);border:1px solid var(--line);border-radius:10px;display:flex;align-items:center;justify-content:space-between;gap:.35rem;flex-wrap:wrap}
.catalog-summary strong{font-size:1.25rem;font-variant-numeric:tabular-nums}
.service-card{display:grid;grid-template-columns:auto minmax(0,1fr) auto;align-items:center;gap:.85rem;min-height:6rem;text-decoration:none;color:var(--ink);background:var(--surface);border:1px solid var(--line);border-radius:var(--radius);padding:.8rem 1rem;box-shadow:var(--shadow);transition:transform .18s ease,border-color .18s ease,box-shadow .18s ease}
.service-name{display:block;font-size:1.05rem;font-weight:730;overflow-wrap:anywhere}
.service-card small{display:block;font-size:.81rem;margin-top:.2rem;overflow-wrap:anywhere}
.service-aside{display:flex;align-items:center;gap:.55rem;color:var(--muted)}
.service-card:hover{transform:translateY(-2px);border-color:var(--highlight);box-shadow:var(--shadow)}
.status{display:inline-flex;align-items:center;flex:none;gap:.38rem;border-radius:999px;background:var(--neutral-bg);color:var(--neutral);font-size:.76rem;line-height:1.2;font-weight:720;padding:.34rem .55rem;white-space:nowrap}
.status .pb-icon{inline-size:1.25em;block-size:1.25em}
.status-up{background:var(--ok-bg);color:var(--ok)}
.status-down{background:var(--warn-bg);color:var(--warn)}
.status-paused{background:var(--paused-bg);color:var(--paused)}
.service-meta{display:flex;align-items:center;flex-wrap:wrap;gap:.3rem .65rem}
.empty{color:var(--muted);margin:0;padding:.35rem 0}
.pager,.button-row{display:flex;flex-wrap:wrap;align-items:center;gap:.55rem}
.pager{margin-block:.8rem 1.15rem}
.button,button{display:inline-flex;align-items:center;justify-content:center;gap:.42rem;border:1px solid var(--edge);border-radius:8px;background:var(--subtle);color:var(--button-ink);padding:.48rem .75rem;min-height:2.45rem;font:650 .88rem/1.2 system-ui,sans-serif;text-decoration:none;cursor:pointer;transition:background-color .16s ease,border-color .16s ease,transform .16s ease}
.button:hover,button:hover{background:var(--tint);border-color:var(--highlight)}
.button:active,button:active{transform:translateY(1px)}
.button-primary,.form-panel button[type=submit]{background:var(--primary);border-color:var(--primary);color:var(--primary-ink)}
.button-primary:hover,.form-panel button[type=submit]:hover{background:var(--primary-hover);border-color:var(--primary-hover)}
.button-small{padding:.36rem .6rem;min-height:2.15rem;font-size:.78rem}
.segmented{margin:0;display:inline-flex;align-items:center;gap:.2rem;background:var(--subtle);border:1px solid var(--line);border-radius:9px;padding:.2rem}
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
.form-error{display:flex;align-items:start;gap:.55rem;color:var(--warn);background:var(--warn-bg);border-radius:8px;padding:.7rem .85rem;margin-block:.7rem 1rem}
.form-error .pb-icon{margin-top:.15em}
.service-edit-trigger[hidden],.edit-fallback[hidden],[data-edit-close][hidden]{display:none}
.edit-fallback>div{margin-top:.8rem}
.edit-actions{margin-top:1rem}
.service-editor{width:min(42rem,calc(100% - 2rem));max-height:calc(100% - 2rem);overflow:auto;overscroll-behavior:contain;margin:auto;background:var(--surface);color:var(--ink);border:1px solid var(--line);border-radius:var(--radius);padding:clamp(1rem,4vw,1.65rem);box-shadow:0 15px 60px #0005}
.service-editor[open]{animation:arrive .18s ease-out both}
.service-editor::backdrop{background:#08131bb3}
.service-editor button[type=submit]{background:var(--primary);border-color:var(--primary);color:var(--primary-ink)}
.service-editor button[type=submit]:hover{background:var(--primary-hover);border-color:var(--primary-hover)}
.field{display:grid;gap:.3rem;font-weight:640;font-size:.88rem;color:var(--ink);margin:0 0 .8rem}
input:not([type=hidden]):not([type=checkbox]),textarea{font:inherit;color:var(--ink);background:var(--surface);border:1px solid var(--edge);border-radius:8px;padding:.55rem .65rem;width:100%;min-width:0;max-width:36rem}
textarea{min-height:6rem;resize:vertical}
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
.monitor-summary{display:grid;grid-template-columns:repeat(6,minmax(0,1fr));gap:.5rem;margin:.6rem 0 1rem}
.monitor-count{padding:.65rem .5rem;background:var(--subtle);border:1px solid var(--line);border-radius:8px;display:grid;justify-items:start;gap:.35rem}
.monitor-count strong{font-size:1.8rem;line-height:1;font-variant-numeric:tabular-nums}
.monitor-count.down strong{color:var(--warn)}
.monitor-count.stale strong,.monitor-count.unavailable strong{color:var(--paused)}
.monitor-order{font-size:.84rem}
.monitor-list{list-style:none;padding:0;margin:0;display:grid;gap:.45rem}
.monitor-row{display:grid;grid-template-columns:minmax(12rem,1fr) minmax(0,1.5fr) auto;gap:1rem;align-items:center;padding:.85rem;border:1px solid var(--line);border-inline-start:4px solid var(--line);border-radius:8px;color:var(--ink);text-decoration:none}
.monitor-row:hover{background:var(--subtle);border-color:var(--highlight)}
.monitor-row.down,.monitor-detail.down{border-inline-start:4px solid var(--warn)}
.monitor-row.stale,.monitor-row.unavailable,.monitor-detail.stale,.monitor-detail.unavailable{border-inline-start:4px solid var(--paused)}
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
.monitor-kpis>div{padding:.75rem;background:var(--subtle);border-radius:8px}
.monitor-kpis dd{font-size:clamp(1rem,2.2vw,1.65rem);letter-spacing:-.025em}
.monitor-trend{display:flex;gap:4px;min-height:1.4rem}
.trend-sample{flex:1;border-radius:3px;background:var(--ok);min-width:2px}
.trend-sample.down{background:var(--warn)}
.monitor-empty{text-align:center;padding:1.75rem 1rem;background:var(--subtle);border-radius:10px}
.monitor-empty p{color:var(--muted)}
@media(max-width:64rem){.monitor-summary{grid-template-columns:repeat(3,minmax(0,1fr))}.monitor-row{grid-template-columns:minmax(0,1fr) auto;gap:.6rem}.monitor-row .monitor-readouts{grid-row:2;grid-column:1/-1}.monitor-row>.pb-icon{grid-row:1;grid-column:2}.monitor-detail .monitor-readouts{grid-template-columns:repeat(3,minmax(0,1fr))}}
@media(max-width:35rem){.monitor-summary{grid-template-columns:repeat(2,minmax(0,1fr))}.monitor-row{padding:.65rem}.monitor-readouts{grid-template-columns:repeat(2,minmax(0,1fr))}.monitor-row .monitor-readouts>div:last-child{grid-column:1/-1}.monitor-detail .monitor-readouts{grid-template-columns:repeat(2,minmax(0,1fr))}.monitor-kpis{grid-template-columns:1fr}.monitor-kpis>div{padding:.5rem .65rem}}

/* Request configuration follows the chosen method, with usable HTML fallback. */
fieldset{min-width:0;border:1px solid var(--line);border-radius:8px;padding:.9rem;margin:1rem 0}
legend{font-weight:700;padding:0 .4rem}
.field select{font:inherit;color:var(--ink);background:var(--surface);border:1px solid var(--edge);border-radius:8px;padding:.55rem .65rem;width:100%;min-width:0;max-width:36rem}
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
"
