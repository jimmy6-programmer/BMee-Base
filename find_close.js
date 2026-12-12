const fs = require('fs');
const p = 'D:/Base project/apps/admin/src/components/admin/pages/ProductsPage.tsx';
let s = fs.readFileSync(p,'utf8');
const start = s.indexOf('<FormDialog\n          open={isEditDialogOpen}');
if(start === -1) { console.log('no'); process.exit(0); }
let depth = 0;
// simple scan
let i = start;
let inString = false;
let sc = null;
for(let j=start; j<s.length; j++) {
  const ch = s[j];
  if(inString) {
    if(ch === '\\\\') { j++; continue; }
    if(ch === sc) { inString = false; sc = null; }
    continue;
  }
  if(ch === '\"' || ch === \"'\" || ch === '') { inString = true; sc = ch; continue; }
  if(s.substr(j,2) === '</') {
    let k = j+2;
    while(k<s.length && /\s/.test(s[k])) k++;
    if(s.substr(k,10) === 'FormDialog') {
      console.log('close at', j);
      process.exit(0);
    }
  }
  if(s.substr(j,1) === '<' && s.substr(j,2) !== '</' && s.substr(j,4) !== '<!--') {
    let k = j+1;
    if(/\w/.test(s[k])) {
      // check
    }
  }
}
console.log('nf');
