import fs from 'node:fs/promises';
import os from 'node:os';

/**
 * Was verbraucht Pictscher gerade? Prozessor und Arbeitsspeicher, aufgeteilt nach Prozessen
 * (Server, ffmpeg, exiftool …), dazu Grenzen des Containers und Last des ganzen NAS.
 *
 * Unter Linux kommen die Zahlen aus /proc: der Server-Prozess und alles, was er gestartet hat (auch über
 * Zwischenstufen). Fremde Prozesse zählen nicht mit, auch wenn sie sichtbar sind (etwa ohne eigenen
 * Container oder mit --pid=host). Sonst (Windows, macOS) nur der Server-Prozess selbst.
 * Die Prozessorlast ist ein Durchschnitt seit der letzten Messung (erste Messung: über 0.5 Sekunden).
 */

export interface Prozess {
  pid: number;
  /** Kurzname: server, ffmpeg, exiftool, andere */
  art: 'server' | 'ffmpeg' | 'exiftool' | 'andere';
  name: string;
  /** Prozent eines Kerns (100 = ein Kern voll ausgelastet) */
  cpu: number;
  bytes: number;
  seitSekunden: number | null;
}

export interface Verbrauch {
  kerne: number;
  /** Prozessorlast von Pictscher in Prozent des ganzen Rechners (alle Kerne = 100) */
  cpuProzent: number;
  /** Durchschnittliche Last des ganzen NAS über 1, 5, 15 Minuten (nur Linux) */
  systemLast: [number, number, number] | null;
  speicher: {
    /** Arbeitsspeicher aller Pictscher-Prozesse */
    belegt: number;
    /** Grenze des Containers, falls gesetzt */
    grenze: number | null;
    nasGesamt: number;
    nasFrei: number;
  };
  prozesse: Prozess[];
}

const TICKS = 100; // USER_HZ unter Linux ist praktisch immer 100

interface Probe {
  zeit: number;
  ticks: Map<number, number>;
}
let letzteProbe: Probe | null = null;

async function lesen(datei: string): Promise<string | null> {
  try {
    return await fs.readFile(datei, 'utf8');
  } catch {
    return null;
  }
}

interface Roh {
  pid: number;
  eltern: number;
  name: string;
  befehl: string;
  ticks: number;
  start: number;
  bytes: number;
}

async function prozessLesen(pid: number): Promise<Roh | null> {
  const [stat, status, befehl] = await Promise.all([lesen(`/proc/${pid}/stat`), lesen(`/proc/${pid}/status`), lesen(`/proc/${pid}/cmdline`)]);
  if (!stat || !status) return null;
  // Der Name steht in Klammern und darf Leerzeichen enthalten; die Felder danach sind fest
  const zu = stat.lastIndexOf(')');
  const name = stat.slice(stat.indexOf('(') + 1, zu);
  const felder = stat.slice(zu + 2).split(' ');
  const eltern = Number(felder[1]);
  const ticks = Number(felder[11]) + Number(felder[12]); // utime + stime
  const start = Number(felder[19]);
  const rss = /VmRSS:\s+(\d+) kB/.exec(status);
  return { pid, eltern, name, befehl: (befehl ?? '').replaceAll('\0', ' '), ticks, start, bytes: rss ? Number(rss[1]) * 1024 : 0 };
}

async function alleLesen(): Promise<Roh[]> {
  let eintraege: string[];
  try {
    eintraege = await fs.readdir('/proc');
  } catch {
    return [];
  }
  const pids = eintraege.filter((e) => /^\d+$/.test(e)).map(Number);
  const alle = (await Promise.all(pids.map(prozessLesen))).filter((p): p is Roh => p !== null);
  return nurEigene(alle, process.pid).filter((p) => p.bytes > 0);
}

/** Der Prozess `wurzel` und alle seine Nachkommen. */
export function nurEigene<T extends { pid: number; eltern: number }>(alle: T[], wurzel: number): T[] {
  const kinder = new Map<number, T[]>();
  for (const p of alle) kinder.set(p.eltern, [...(kinder.get(p.eltern) ?? []), p]);
  const ergebnis: T[] = [];
  const offen = alle.filter((p) => p.pid === wurzel);
  const gesehen = new Set<number>();
  while (offen.length) {
    const p = offen.pop()!;
    if (gesehen.has(p.pid)) continue;
    gesehen.add(p.pid);
    ergebnis.push(p);
    offen.push(...(kinder.get(p.pid) ?? []));
  }
  return ergebnis;
}

export function artVon(name: string, befehl: string): Prozess['art'] {
  if (name === 'ffmpeg' || name === 'ffprobe') return 'ffmpeg';
  if (/exiftool/i.test(befehl) || name === 'exiftool') return 'exiftool';
  if (name === 'node' || name.startsWith('node')) return 'server';
  return 'andere';
}

async function containerGrenze(): Promise<number | null> {
  const v2 = (await lesen('/sys/fs/cgroup/memory.max'))?.trim();
  if (v2 && v2 !== 'max' && /^\d+$/.test(v2)) return Number(v2);
  const v1 = (await lesen('/sys/fs/cgroup/memory/memory.limit_in_bytes'))?.trim();
  // v1 meldet «keine Grenze» als riesige Zahl
  if (v1 && /^\d+$/.test(v1) && Number(v1) < os.totalmem()) return Number(v1);
  return null;
}

async function laufzeitSystem(): Promise<number | null> {
  const t = await lesen('/proc/uptime');
  return t ? Number(t.split(' ')[0]) : null;
}

// Für Windows/macOS (Entwicklung): nur der eigene Prozess
let letzteEigene: { zeit: number; cpu: NodeJS.CpuUsage } | null = null;
function eigenerProzess(): Prozess {
  const jetzt = Date.now();
  const cpu = process.cpuUsage();
  let prozent = 0;
  if (letzteEigene) {
    const ms = jetzt - letzteEigene.zeit;
    const mikro = cpu.user - letzteEigene.cpu.user + (cpu.system - letzteEigene.cpu.system);
    prozent = ms > 0 ? (mikro / 1000 / ms) * 100 : 0;
  }
  letzteEigene = { zeit: jetzt, cpu };
  return { pid: process.pid, art: 'server', name: 'node', cpu: runden(prozent), bytes: process.memoryUsage().rss, seitSekunden: Math.round(process.uptime()) };
}

const runden = (x: number) => Math.round(x * 10) / 10;

export async function verbrauchMessen(): Promise<Verbrauch> {
  const kerne = os.availableParallelism?.() ?? os.cpus().length;
  let roh = await alleLesen();
  let prozesse: Prozess[];

  if (!roh.length) {
    if (!letzteEigene) {
      eigenerProzess();
      await new Promise((r) => setTimeout(r, 500));
    }
    prozesse = [eigenerProzess()];
  } else {
    if (!letzteProbe || Date.now() - letzteProbe.zeit > 120_000) {
      // Keine brauchbare frühere Messung: kurz zweimal messen
      letzteProbe = { zeit: Date.now(), ticks: new Map(roh.map((p) => [p.pid, p.ticks])) };
      await new Promise((r) => setTimeout(r, 500));
      roh = await alleLesen();
    }
    const jetzt = Date.now();
    const sekunden = Math.max(0.001, (jetzt - letzteProbe.zeit) / 1000);
    const uptime = await laufzeitSystem();
    prozesse = roh.map((p) => {
      const vorher = letzteProbe!.ticks.get(p.pid) ?? p.ticks;
      return {
        pid: p.pid,
        art: p.pid === process.pid ? 'server' : artVon(p.name, p.befehl),
        name: p.name,
        cpu: runden((((p.ticks - vorher) / TICKS) / sekunden) * 100),
        bytes: p.bytes,
        seitSekunden: uptime != null ? Math.max(0, Math.round(uptime - p.start / TICKS)) : null,
      };
    });
    letzteProbe = { zeit: jetzt, ticks: new Map(roh.map((p) => [p.pid, p.ticks])) };
  }

  prozesse.sort((a, b) => b.cpu - a.cpu || b.bytes - a.bytes);
  const summeCpu = prozesse.reduce((s, p) => s + p.cpu, 0);
  const last = os.loadavg();
  return {
    kerne,
    cpuProzent: runden(Math.min(100, summeCpu / kerne)),
    systemLast: last.some((l) => l > 0) ? [runden(last[0]!), runden(last[1]!), runden(last[2]!)] : null,
    speicher: {
      belegt: prozesse.reduce((s, p) => s + p.bytes, 0),
      grenze: await containerGrenze(),
      nasGesamt: os.totalmem(),
      nasFrei: os.freemem(),
    },
    prozesse: prozesse.slice(0, 12),
  };
}
