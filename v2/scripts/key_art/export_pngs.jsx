// Photoshop: File > Scripts > Browse. Flattens every key_art/psd/*.psd to key_art/export/*.png,
// picking up re-rendered layers. The PSDs themselves aren't saved.
#target photoshop

(function () {
	var art = new File($.fileName).parent.parent.parent.fsName + "/resources/img/marketing/key_art";
	new Folder(art + "/export").create();
	var psds = new Folder(art + "/psd").getFiles("*.psd");
	for (var i = 0; i < psds.length; i++) {
		var doc = app.open(psds[i]);
		try {
			executeAction(stringIDToTypeID("placedLayerUpdateAllModified"), undefined, DialogModes.NO);
		} catch (e) {
			// Photoshop throws when no linked file has changed.
		}
		var png = new File(art + "/export/" + doc.name.replace(/\.psd$/i, ".png"));
		doc.saveAs(png, new PNGSaveOptions(), true, Extension.LOWERCASE);
		doc.close(SaveOptions.DONOTSAVECHANGES);
	}
	alert("Exported " + psds.length + " PNGs to " + art + "/export");
})();
