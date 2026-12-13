/**
 * Vectopen — informes por CORREO → issues de GitHub (Google Apps Script).
 *
 * La app («Contactar / informar de un error» ▸ «Enviar por correo») abre un
 * correo a malabo1990+vectopen@gmail.com con el informe. Este script, en
 * TU Gmail, mira cada 10 minutos esos correos y crea un issue con ellos.
 *
 *  · PRIVACIDAD: el repositorio es público → nunca se publica el correo del
 *    remitente ni la línea «Contacto:»; se quitan también otros correos y
 *    rutas con nombre de usuario. Al remitente se le contesta en privado con
 *    el enlace del issue.
 *  · ANTISPAM: solo se aceptan correos que llevan la marca de la app
 *    <!-- vectopen-report kind=… version=… os=… --> y como mucho
 *    MAX_POR_REMITENTE_DIA informes por remitente y día.
 *  · Las etiquetas (bug / enhancement, os:…, versión) las pone la Action
 *    triage-reports.yml al ver la marca; aquí se añade «por-correo».
 *
 * Instalación: ver README.md de esta carpeta.
 */

var REPO = 'malabo1990/-Vectopen';
var DIRECCION = 'malabo1990+vectopen@gmail.com';
var ETIQUETA_HECHO = 'vectopen/issue-creado';
var ETIQUETA_RECHAZADO = 'vectopen/rechazado';
var MAX_POR_PASADA = 10;
var MAX_POR_REMITENTE_DIA = 3;
var MAX_CUERPO = 60000;

function procesarInformes() {
  var token = PropertiesService.getScriptProperties().getProperty('GITHUB_TOKEN');
  if (!token) throw new Error('Falta la propiedad GITHUB_TOKEN (Configuración del proyecto ▸ Propiedades del script).');
  var hecho = GmailApp.getUserLabelByName(ETIQUETA_HECHO) || GmailApp.createLabel(ETIQUETA_HECHO);
  var rechazado = GmailApp.getUserLabelByName(ETIQUETA_RECHAZADO) || GmailApp.createLabel(ETIQUETA_RECHAZADO);
  var q = 'to:' + DIRECCION + ' -label:' + ETIQUETA_HECHO.replace('/', '-') +
          ' -label:' + ETIQUETA_RECHAZADO.replace('/', '-') + ' newer_than:7d';
  var hilos = GmailApp.search(q, 0, MAX_POR_PASADA);
  var cuenta = cuentaDelDia_();
  hilos.forEach(function (hilo) {
    var msg = hilo.getMessages()[0];
    var cuerpo = msg.getPlainBody() || '';
    var remitente = (msg.getFrom().match(/<([^>]+)>/) || [null, msg.getFrom()])[1].toLowerCase();
    var m = cuerpo.match(/<!-- vectopen-report kind=(\S+) version=(\S+) os=(\S+) -->/);
    if (!m || cuerpo.length > MAX_CUERPO) {
      hilo.addLabel(rechazado);   // sin la marca de la app: no es un informe
      return;
    }
    cuenta[remitente] = (cuenta[remitente] || 0) + 1;
    if (cuenta[remitente] > MAX_POR_REMITENTE_DIA) {
      hilo.addLabel(rechazado);
      return;
    }
    var titulo = (msg.getSubject() || '').trim() || ('[Informe por correo] Vectopen ' + m[2]);
    var texto = limpiar_(cuerpo.substring(cuerpo.indexOf('<!-- vectopen-report')), remitente);
    texto += '\n\n---\n_Recibido por correo desde la app (el correo del remitente no se publica)._';
    var res = UrlFetchApp.fetch('https://api.github.com/repos/' + REPO + '/issues', {
      method: 'post',
      contentType: 'application/json',
      headers: { Authorization: 'Bearer ' + token, Accept: 'application/vnd.github+json' },
      payload: JSON.stringify({ title: titulo.substring(0, 200), body: texto, labels: ['from-app', 'por-correo'].concat(m[1] === 'tablet' ? ['tableta'] : []) }),
      muteHttpExceptions: true
    });
    if (res.getResponseCode() !== 201) {
      console.error('GitHub ' + res.getResponseCode() + ': ' + res.getContentText().substring(0, 300));
      return;   // se reintenta en la siguiente pasada
    }
    var issue = JSON.parse(res.getContentText());
    hilo.addLabel(hecho);
    hilo.markRead();
    msg.reply('¡Gracias! Tu informe ya está en GitHub: ' + issue.html_url +
      '\n(Tu dirección de correo no aparece en él.)\n\nThanks! Your report is now on GitHub: ' + issue.html_url);
  });
  guardarCuenta_(cuenta);
}

/** Quita datos personales: el remitente, la línea «Contacto:», cualquier
 *  correo y las rutas con nombre de usuario. */
function limpiar_(t, remitente) {
  t = t.split(remitente).join('(remitente)');
  t = t.replace(/^\*\*Contacto:\*\*.*$/gim, '**Contacto:** _(recibido por correo, privado)_');
  t = t.replace(/[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}/gi, '(correo oculto)');
  t = t.replace(/([A-Z]:[\\/]Users[\\/]|\/home\/|\/Users\/)[^\\/\s"']+/gi, '$1…');
  return t;
}

function cuentaDelDia_() {
  var p = PropertiesService.getScriptProperties();
  var hoy = Utilities.formatDate(new Date(), 'UTC', 'yyyy-MM-dd');
  var d = JSON.parse(p.getProperty('CUENTA') || '{}');
  return d.dia === hoy ? d.n : {};
}

function guardarCuenta_(n) {
  var hoy = Utilities.formatDate(new Date(), 'UTC', 'yyyy-MM-dd');
  PropertiesService.getScriptProperties().setProperty('CUENTA', JSON.stringify({ dia: hoy, n: n }));
}

/** Ejecutar UNA vez: crea el disparador cada 10 minutos. */
function instalar() {
  ScriptApp.getProjectTriggers().forEach(function (t) {
    if (t.getHandlerFunction() === 'procesarInformes') ScriptApp.deleteTrigger(t);
  });
  ScriptApp.newTrigger('procesarInformes').timeBased().everyMinutes(10).create();
}
