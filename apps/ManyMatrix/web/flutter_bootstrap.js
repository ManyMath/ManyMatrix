{{flutter_js}}
{{flutter_build_config}}

// CanvasKit loads from the build's own canvaskit/ directory. Fallback fonts
// for characters the bundled Roboto lacks (other scripts, emoji) still come
// from fonts.gstatic.com, because messages can contain any of them and
// must render.
_flutter.loader.load({
  config: {
    canvasKitBaseUrl: "canvaskit/",
  },
});
