declare module 'node:child_process' {
  export function spawn(file:string,args:string[]): {
    stdin:{write(line:string):boolean;end():void;on(name:'error',cb:(e:Error)=>void):void}
    stdout:{on(name:'data',cb:(data:Uint8Array)=>void):void}
    stderr:{on(name:'data',cb:(data:Uint8Array)=>void):void}
    on(name:'error',cb:(err:Error)=>void):void
    on(name:'close',cb:()=>void):void
    kill():void
  }
}
declare module 'node:fs' {export function existsSync(path:string):boolean}
declare module 'node:url' {export function fileURLToPath(url:URL):string}
declare module 'node:child_process' {
  export function execFile(file:string,args:string[],options:{timeout:number,maxBuffer:number},
    callback:(error:Error|null,stdout:string,stderr:string)=>void):unknown
}
declare module 'node:crypto' {
  export function createHash(algorithm:string):{update(input:string):{digest(type:'hex'):string}}
}
declare const process:{env:Record<string,string|undefined>}
declare module 'node:fs' {export function readFileSync(path:string,encoding:'utf8'):string}
declare module 'node:sqlite' {
  export class DatabaseSync {
    constructor(path:string,options:{readOnly:boolean})
    prepare(sql:string):{get(...args:string[]):unknown}
    close():void
  }
}
