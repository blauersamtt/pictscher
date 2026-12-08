declare module 'heic-decode' {
  interface Bild {
    width: number;
    height: number;
    data: Uint8ClampedArray;
  }
  export default function decode(eingabe: { buffer: ArrayBufferLike | Uint8Array }): Promise<Bild>;
}
