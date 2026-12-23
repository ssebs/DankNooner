// Photoshop: File > Scripts > Browse. Builds key_art/psd/<format>.psd from layout.json, with every
// layer linked to key_art/layers/. Existing PSDs are never touched: delete one to rebuild it.
// Render the layers first (F6 on key_art_studio.tscn).
#target photoshop

var ART = new File($.fileName).parent.parent.parent.fsName + "/resources/img/marketing/key_art";

function readLayout() {
	var file = new File(ART + "/layout.json");
	if (!file.open("r")) {
		throw new Error("No " + file.fsName + ". Run key_art_studio.tscn first.");
	}
	// ExtendScript has no JSON; the file is our own.
	var layout = eval("(" + file.read() + ")");
	file.close();
	return layout;
}

function placeLinked(file) {
	var desc = new ActionDescriptor();
	desc.putPath(charIDToTypeID("null"), file);
	desc.putBoolean(charIDToTypeID("Lnkd"), true);
	executeAction(charIDToTypeID("Plc "), desc, DialogModes.NO);
	return app.activeDocument.activeLayer;
}

// The active smart object's whole frame. layer.bounds skips transparent margins.
function frame() {
	var ref = new ActionReference();
	ref.putEnumerated(charIDToTypeID("Lyr "), charIDToTypeID("Ordn"), charIDToTypeID("Trgt"));
	var corners = executeActionGet(ref)
		.getObjectValue(stringIDToTypeID("smartObjectMore"))
		.getList(stringIDToTypeID("transform"));
	var x = corners.getDouble(0);
	var y = corners.getDouble(1);
	return { x: x, y: y, w: corners.getDouble(4) - x, h: corners.getDouble(5) - y };
}

function addLayer(doc, spec) {
	var layer = placeLinked(new File(ART + "/layers/" + spec.file));
	var at = frame();
	layer.resize((spec.w / at.w) * 100, (spec.h / at.h) * 100, AnchorPosition.MIDDLECENTER);
	at = frame();
	layer.translate(spec.x - at.x, spec.y - at.y);
	layer.name = spec.name;
	layer.move(doc, ElementPlacement.PLACEATBEGINNING);
	return layer;
}

function build(format, psd) {
	var doc = app.documents.add(
		new UnitValue(format.w, "px"),
		new UnitValue(format.h, "px"),
		72,
		format.name,
		NewDocumentMode.RGB,
		DocumentFill.TRANSPARENT
	);
	var blank = doc.activeLayer;
	var groups = {};
	var hiddenGroups = [];
	for (var i = 0; i < format.layers.length; i++) {
		var spec = format.layers[i];
		var layer = addLayer(doc, spec);
		if (spec.group === "") {
			layer.visible = spec.visible;
			continue;
		}
		var group = groups[spec.group];
		if (!group) {
			group = doc.layerSets.add();
			group.name = spec.group;
			group.move(doc, ElementPlacement.PLACEATBEGINNING);
			if (!spec.visible) {
				hiddenGroups.push(group);
			}
			groups[spec.group] = group;
		}
		layer.move(group, ElementPlacement.INSIDE);
	}
	for (var j = 0; j < hiddenGroups.length; j++) {
		hiddenGroups[j].visible = false;
	}
	blank.remove();
	doc.saveAs(psd, new PhotoshopSaveOptions(), false, Extension.LOWERCASE);
	doc.close(SaveOptions.DONOTSAVECHANGES);
}

(function () {
	var units = app.preferences.rulerUnits;
	app.preferences.rulerUnits = Units.PIXELS;
	var formats = readLayout().formats;
	new Folder(ART + "/psd").create();
	var built = [];
	var skipped = [];
	for (var i = 0; i < formats.length; i++) {
		var psd = new File(ART + "/psd/" + formats[i].name + ".psd");
		if (psd.exists) {
			skipped.push(formats[i].name);
			continue;
		}
		build(formats[i], psd);
		built.push(formats[i].name);
	}
	app.preferences.rulerUnits = units;
	alert("Built " + built.length + " PSDs.\nKept existing: " + (skipped.join(", ") || "none"));
})();
