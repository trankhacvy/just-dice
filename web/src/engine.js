// Cloudflare Pages takes no file over 25 MB and the engine is 32 MB, so the build
// ships it compressed. Godot still asks for index.wasm: unpack it on the way.
const ENGINE = "index.wasm";
const PACKED = "index.wasm.bin";
const plainFetch = window.fetch.bind(window);

window.fetch = async (resource, options) => {
  const url = typeof resource === "string" ? resource : resource.url;
  if (!url.split("?")[0].endsWith(ENGINE)) return plainFetch(resource, options);

  const packed = await plainFetch(url.replace(ENGINE, PACKED), options);
  if (!packed.ok) return packed;

  const body = packed.body.pipeThrough(new DecompressionStream("gzip"));
  return new Response(body, { headers: { "content-type": "application/wasm" } });
};
