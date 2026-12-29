///
/// Generated file. Do not edit.
///
// coverage:ignore-file
// ignore_for_file: type=lint, unused_import
// dart format off

part of 'strings.g.dart';

// Path: <root>
typedef TranslationsEn = Translations; // ignore: unused_element
class Translations with BaseTranslations<AppLocale, Translations> {
	/// Returns the current translations of the given [context].
	///
	/// Usage:
	/// final t = Translations.of(context);
	static Translations of(BuildContext context) => InheritedLocaleData.of<AppLocale, Translations>(context).translations;

	/// You can call this constructor and build your own translation instance of this locale.
	/// Constructing via the enum [AppLocale.build] is preferred.
	Translations({Map<String, Node>? overrides, PluralResolver? cardinalResolver, PluralResolver? ordinalResolver, TranslationMetadata<AppLocale, Translations>? meta})
		: assert(overrides == null, 'Set "translation_overrides: true" in order to enable this feature.'),
		  _meta = meta ?? TranslationMetadata(
		    locale: AppLocale.en,
		    overrides: overrides ?? {},
		    cardinalResolver: cardinalResolver,
		    ordinalResolver: ordinalResolver,
		  ) {
		_meta.setFlatMapFunction(_flatMapFunction);
	}

	/// Metadata for the translations of <en>.
	final TranslationMetadata<AppLocale, Translations> _meta;
	@override TranslationMetadata<AppLocale, Translations> get $meta => _meta;

	/// Access flat map
	dynamic operator[](String key) => _meta.getTranslation(key);

	late final Translations _root = this; // ignore: unused_field

	Translations $copyWith({TranslationMetadata<AppLocale, Translations>? meta}) => Translations(meta: meta ?? this.$meta);

	// Translations
	late final Translations$app$en app = Translations$app$en._(_root);
	late final Translations$boxAuth$en boxAuth = Translations$boxAuth$en._(_root);
	late final Translations$boxBrowser$en boxBrowser = Translations$boxBrowser$en._(_root);
	late final Translations$boxSettings$en boxSettings = Translations$boxSettings$en._(_root);
	late final Translations$fileViewer$en fileViewer = Translations$fileViewer$en._(_root);
	late final Translations$mangaReader$en mangaReader = Translations$mangaReader$en._(_root);
	late final Translations$mediaGallery$en mediaGallery = Translations$mediaGallery$en._(_root);
	late final Translations$mediaPlayback$en mediaPlayback = Translations$mediaPlayback$en._(_root);
	late final Translations$photoViewer$en photoViewer = Translations$photoViewer$en._(_root);
	late final Translations$settings$en settings = Translations$settings$en._(_root);
	late final Translations$shareTarget$en shareTarget = Translations$shareTarget$en._(_root);
	late final Translations$vault$en vault = Translations$vault$en._(_root);
	late final Translations$workspace$en workspace = Translations$workspace$en._(_root);
}

// Path: app
class Translations$app$en {
	Translations$app$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Tamalock'
	String get appName => 'Tamalock';

	late final Translations$app$errors$en errors = Translations$app$errors$en._(_root);
	late final Translations$app$common$en common = Translations$app$common$en._(_root);
	late final Translations$app$localDevice$en localDevice = Translations$app$localDevice$en._(_root);
	late final Translations$app$biometry$en biometry = Translations$app$biometry$en._(_root);
	late final Translations$app$storage$en storage = Translations$app$storage$en._(_root);
	late final Translations$app$unlockPolicy$en unlockPolicy = Translations$app$unlockPolicy$en._(_root);
	late final Translations$app$sort$en sort = Translations$app$sort$en._(_root);
	late final Translations$app$progress$en progress = Translations$app$progress$en._(_root);
}

// Path: boxAuth
class Translations$boxAuth$en {
	Translations$boxAuth$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Create Box'
	String get createBox => 'Create Box';

	/// en: 'Enter a box name'
	String get enterBoxName => 'Enter a box name';

	/// en: 'Password must be at least 6 characters'
	String get passwordTooShort => 'Password must be at least 6 characters';

	/// en: 'Storage location: $locationLabel'
	String storageLocationLabel({required Object locationLabel}) => 'Storage location: ${locationLabel}';

	/// en: 'Box Locked'
	String get boxLocked => 'Box Locked';

	/// en: 'View Contents'
	String get viewContents => 'View Contents';

	/// en: 'Enable $biometry'
	String enableBiometry({required Object biometry}) => 'Enable ${biometry}';
}

// Path: boxBrowser
class Translations$boxBrowser$en {
	Translations$boxBrowser$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations
	late final Translations$boxBrowser$dropZone$en dropZone = Translations$boxBrowser$dropZone$en._(_root);
	late final Translations$boxBrowser$filters$en filters = Translations$boxBrowser$filters$en._(_root);
	late final Translations$boxBrowser$search$en search = Translations$boxBrowser$search$en._(_root);

	/// en: 'Filter & Sort'
	String get filterAndSort => 'Filter & Sort';

	/// en: 'More'
	String get more => 'More';

	/// en: 'Sort'
	String get sortHeader => 'Sort';

	/// en: 'Filter'
	String get filterHeader => 'Filter';

	/// en: 'More Collections'
	String get moreCollections => 'More Collections';

	/// en: 'Rename "$name"…'
	String renameNamed({required Object name}) => 'Rename "${name}"…';

	/// en: 'Delete "$name"'
	String deleteNamed({required Object name}) => 'Delete "${name}"';

	/// en: 'Collection: $label'
	String collectionLabel({required Object label}) => 'Collection: ${label}';

	/// en: 'Unable to Load Items'
	String get unableToLoadItems => 'Unable to Load Items';

	/// en: 'Empty Folder'
	String get emptyFolder => 'Empty Folder';

	/// en: 'Empty Box'
	String get emptyBox => 'Empty Box';

	/// en: 'Drop or paste files here'
	String get dropOrPasteHere => 'Drop or paste files here';

	/// en: 'No image or file on clipboard.'
	String get noClipboardContent => 'No image or file on clipboard.';

	/// en: '(one) {Already in this box.} (other) {$count duplicates skipped.}'
	String duplicatesSkipped({required num count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(count,
		one: 'Already in this box.',
		other: '${count} duplicates skipped.',
	);

	/// en: '(one) {Imported $importedCount · $count duplicate skipped.} (other) {Imported $importedCount · $count duplicates skipped.}'
	String importedWithDuplicates({required num count, required Object importedCount}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(count,
		one: 'Imported ${importedCount} · ${count} duplicate skipped.',
		other: 'Imported ${importedCount} · ${count} duplicates skipped.',
	);

	/// en: 'Rename Collection'
	String get renameCollection => 'Rename Collection';

	late final Translations$boxBrowser$deleteCollectionConfirm$en deleteCollectionConfirm = Translations$boxBrowser$deleteCollectionConfirm$en._(_root);

	/// en: '(one) {Delete $count Item?} (other) {Delete $count Items?}'
	String deleteSelectedTitle({required num count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(count,
		one: 'Delete ${count} Item?',
		other: 'Delete ${count} Items?',
	);

	/// en: 'Selected items and nested folder contents will be permanently removed.'
	String get deleteSelectedMessage => 'Selected items and nested folder contents will be permanently removed.';

	/// en: 'Select'
	String get select => 'Select';

	/// en: 'Deselect'
	String get deselect => 'Deselect';

	/// en: 'Select $name'
	String selectNamed({required Object name}) => 'Select ${name}';

	/// en: 'Deselect $name'
	String deselectNamed({required Object name}) => 'Deselect ${name}';

	/// en: 'Move to Front'
	String get moveToFront => 'Move to Front';

	late final Translations$boxBrowser$deleteNamedConfirm$en deleteNamedConfirm = Translations$boxBrowser$deleteNamedConfirm$en._(_root);

	/// en: 'Box Root'
	String get boxRoot => 'Box Root';

	/// en: 'No collections yet'
	String get noCollectionsYet => 'No collections yet';

	/// en: 'Move selected items'
	String get moveSelectedItems => 'Move selected items';

	/// en: '(one) {Move $count Item} (other) {Move $count Items}'
	String moveItemsHeader({required num count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(count,
		one: 'Move ${count} Item',
		other: 'Move ${count} Items',
	);

	/// en: 'Assign collections'
	String get assignCollections => 'Assign collections';

	/// en: 'Export selected'
	String get exportSelected => 'Export selected';

	/// en: 'Delete selected'
	String get deleteSelected => 'Delete selected';

	/// en: '$count Selected'
	String selectedCount({required Object count}) => '${count} Selected';

	/// en: 'Import or New Folder'
	String get importOrNewFolder => 'Import or New Folder';

	/// en: 'Paste'
	String get paste => 'Paste';
}

// Path: boxSettings
class Translations$boxSettings$en {
	Translations$boxSettings$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations
	late final Translations$boxSettings$sections$en sections = Translations$boxSettings$sections$en._(_root);

	/// en: 'Rename Box'
	String get renameBox => 'Rename Box';

	/// en: 'Box Name'
	String get boxName => 'Box Name';

	/// en: 'Location'
	String get location => 'Location';

	/// en: 'Change Password'
	String get changePassword => 'Change Password';

	/// en: 'Current Password'
	String get currentPassword => 'Current Password';

	/// en: 'New Password'
	String get newPassword => 'New Password';

	/// en: 'Confirm Password'
	String get confirmPassword => 'Confirm Password';

	/// en: 'Update Password'
	String get updatePassword => 'Update Password';

	/// en: 'Password updated'
	String get passwordUpdated => 'Password updated';

	/// en: 'Enter your current password.'
	String get enterCurrentPassword => 'Enter your current password.';

	/// en: 'New password must be at least 6 characters.'
	String get newPasswordTooShort => 'New password must be at least 6 characters.';

	/// en: 'Passwords do not match.'
	String get passwordsDoNotMatch => 'Passwords do not match.';

	/// en: 'Post-Quantum'
	String get encryptionValue => 'Post-Quantum';

	/// en: 'Export Box'
	String get exportBox => 'Export Box';

	/// en: 'Delete Box'
	String get deleteBox => 'Delete Box';

	late final Translations$boxSettings$deleteBoxConfirm$en deleteBoxConfirm = Translations$boxSettings$deleteBoxConfirm$en._(_root);
}

// Path: fileViewer
class Translations$fileViewer$en {
	Translations$fileViewer$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations
	late final Translations$fileViewer$backdrop$en backdrop = Translations$fileViewer$backdrop$en._(_root);

	/// en: 'Rename File'
	String get renameTitle => 'Rename File';

	/// en: 'Delete File?'
	String get deleteTitle => 'Delete File?';

	/// en: '"$name" will be permanently removed from this box.'
	String deleteMessage({required Object name}) => '"${name}" will be permanently removed from this box.';

	late final Translations$fileViewer$externalLink$en externalLink = Translations$fileViewer$externalLink$en._(_root);

	/// en: '$name info'
	String infoLabel({required Object name}) => '${name} info';

	/// en: '$size · $ext'
	String metaSummary({required Object size, required Object ext}) => '${size} · ${ext}';

	/// en: 'FILE'
	String get fileFallbackFormat => 'FILE';

	/// en: 'Preview'
	String get preview => 'Preview';

	/// en: 'Raw'
	String get raw => 'Raw';

	/// en: 'Find in File'
	String get findInFile => 'Find in File';

	/// en: 'Find in file…'
	String get findInFileHint => 'Find in file…';

	/// en: 'File Options'
	String get fileOptions => 'File Options';

	/// en: 'Word Wrap'
	String get wordWrap => 'Word Wrap';

	/// en: 'Disable Word Wrap'
	String get disableWordWrap => 'Disable Word Wrap';

	/// en: '0'
	String get matchZero => '0';

	/// en: 'Previous Match'
	String get previousMatch => 'Previous Match';

	/// en: 'Next Match'
	String get nextMatch => 'Next Match';

	/// en: 'Close Find'
	String get closeFind => 'Close Find';

	/// en: '$size exceeds the 16 MiB in-RAM preview limit.'
	String exceedsPreviewLimit({required Object size}) => '${size} exceeds the 16 MiB in-RAM preview limit.';

	/// en: 'Invalid inline SVG'
	String get invalidInlineSvg => 'Invalid inline SVG';

	/// en: 'External media blocked'
	String get externalMediaBlocked => 'External media blocked';
}

// Path: mangaReader
class Translations$mangaReader$en {
	Translations$mangaReader$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Failed to load page $page'
	String pageLoadFailed({required Object page}) => 'Failed to load page ${page}';

	/// en: 'Unable to decrypt or decode this page.'
	String get pageDecodeFailed => 'Unable to decrypt or decode this page.';

	/// en: 'Pages 1–$totalPages'
	String pagesRange({required Object totalPages}) => 'Pages 1–${totalPages}';

	/// en: 'Page $page'
	String pageFallback({required Object page}) => 'Page ${page}';

	/// en: 'Unable to open comic archive.'
	String get openArchiveFailed => 'Unable to open comic archive.';
}

// Path: mediaGallery
class Translations$mediaGallery$en {
	Translations$mediaGallery$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Play $title'
	String playItem({required Object title}) => 'Play ${title}';
}

// Path: mediaPlayback
class Translations$mediaPlayback$en {
	Translations$mediaPlayback$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations
	late final Translations$mediaPlayback$clips$en clips = Translations$mediaPlayback$clips$en._(_root);
	late final Translations$mediaPlayback$nowPlaying$en nowPlaying = Translations$mediaPlayback$nowPlaying$en._(_root);
	late final Translations$mediaPlayback$repeat$en repeat = Translations$mediaPlayback$repeat$en._(_root);
	late final Translations$mediaPlayback$audio$en audio = Translations$mediaPlayback$audio$en._(_root);
	late final Translations$mediaPlayback$video$en video = Translations$mediaPlayback$video$en._(_root);

	/// en: '$title info'
	String infoLabel({required Object title}) => '${title} info';
}

// Path: photoViewer
class Translations$photoViewer$en {
	Translations$photoViewer$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'DETAILS'
	String get detailsHeader => 'DETAILS';

	/// en: 'COLLECTIONS'
	String get collectionsHeader => 'COLLECTIONS';

	/// en: 'PHOTO'
	String get photoFallbackFormat => 'PHOTO';

	/// en: 'Previous'
	String get previous => 'Previous';

	/// en: 'Next'
	String get next => 'Next';

	/// en: '$name details'
	String detailsLabel({required Object name}) => '${name} details';

	/// en: 'Photo Actions'
	String get actions => 'Photo Actions';

	/// en: 'Rotate 90°'
	String get rotate90 => 'Rotate 90°';

	/// en: 'Slideshow'
	String get slideshow => 'Slideshow';

	/// en: 'Stop Slideshow'
	String get stopSlideshow => 'Stop Slideshow';

	/// en: 'Move to Folder…'
	String get moveToFolderEllipsis => 'Move to Folder…';

	/// en: 'Collections…'
	String get collectionsEllipsis => 'Collections…';

	/// en: ', '
	String get listSeparator => ', ';

	late final Translations$photoViewer$exif$en exif = Translations$photoViewer$exif$en._(_root);

	/// en: 'Delete Photo?'
	String get deleteTitle => 'Delete Photo?';

	/// en: '"$name" will be permanently removed from this box.'
	String deleteMessage({required Object name}) => '"${name}" will be permanently removed from this box.';

	/// en: 'Rename Photo'
	String get renameTitle => 'Rename Photo';

	/// en: 'Move Photo'
	String get moveTitle => 'Move Photo';

	late final Translations$photoViewer$vision$en vision = Translations$photoViewer$vision$en._(_root);
}

// Path: settings
class Translations$settings$en {
	Translations$settings$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations
	late final Translations$settings$categories$en categories = Translations$settings$categories$en._(_root);
	late final Translations$settings$sections$en sections = Translations$settings$sections$en._(_root);
	late final Translations$settings$appearance$en appearance = Translations$settings$appearance$en._(_root);
	late final Translations$settings$glassStyle$en glassStyle = Translations$settings$glassStyle$en._(_root);
	late final Translations$settings$deleteOriginals$en deleteOriginals = Translations$settings$deleteOriginals$en._(_root);
	late final Translations$settings$syncedFolder$en syncedFolder = Translations$settings$syncedFolder$en._(_root);
	late final Translations$settings$iCloud$en iCloud = Translations$settings$iCloud$en._(_root);
	late final Translations$settings$lockOnBackground$en lockOnBackground = Translations$settings$lockOnBackground$en._(_root);
	late final Translations$settings$lockOnFold$en lockOnFold = Translations$settings$lockOnFold$en._(_root);
	late final Translations$settings$blockScreenshots$en blockScreenshots = Translations$settings$blockScreenshots$en._(_root);
	late final Translations$settings$lockScreenMedia$en lockScreenMedia = Translations$settings$lockScreenMedia$en._(_root);

	/// en: 'Post-Quantum v2'
	String get encryptionValue => 'Post-Quantum v2';

	late final Translations$settings$keyDerivation$en keyDerivation = Translations$settings$keyDerivation$en._(_root);
	late final Translations$settings$biometrics$en biometrics = Translations$settings$biometrics$en._(_root);
	late final Translations$settings$acknowledgements$en acknowledgements = Translations$settings$acknowledgements$en._(_root);
	late final Translations$settings$version$en version = Translations$settings$version$en._(_root);
}

// Path: shareTarget
class Translations$shareTarget$en {
	Translations$shareTarget$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Save to Tamalock'
	String get title => 'Save to Tamalock';

	/// en: 'Root'
	String get rootFolder => 'Root';

	/// en: 'Destination Folder'
	String get destinationFolder => 'Destination Folder';

	/// en: 'No Boxes Yet'
	String get noBoxesYet => 'No Boxes Yet';

	/// en: 'Create a box in Tamalock before saving files.'
	String get noBoxesBody => 'Create a box in Tamalock before saving files.';

	/// en: '(one) {$count item ready to encrypt} (other) {$count items ready to encrypt}'
	String itemsReadyToEncrypt({required num count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(count,
		one: '${count} item ready to encrypt',
		other: '${count} items ready to encrypt',
	);

	/// en: '(one) {$count item} (other) {$count items}'
	String itemCount({required num count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(count,
		one: '${count} item',
		other: '${count} items',
	);

	/// en: '(one) {Save $count Item} (other) {Save $count Items}'
	String saveItems({required num count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(count,
		one: 'Save ${count} Item',
		other: 'Save ${count} Items',
	);
}

// Path: vault
class Translations$vault$en {
	Translations$vault$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Destination'
	String get destination => 'Destination';

	late final Translations$vault$errors$en errors = Translations$vault$errors$en._(_root);

	/// en: 'PDF'
	String get pdfFallbackTitle => 'PDF';

	/// en: 'Comic'
	String get comicFallbackTitle => 'Comic';
}

// Path: workspace
class Translations$workspace$en {
	Translations$workspace$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Boxes'
	String get boxesTitle => 'Boxes';

	/// en: '$boxName settings'
	String boxSettingsLabel({required Object boxName}) => '${boxName} settings';

	/// en: '$boxName options'
	String boxOptionsLabel({required Object boxName}) => '${boxName} options';

	/// en: 'Search Boxes'
	String get searchBoxes => 'Search Boxes';

	/// en: 'Box actions'
	String get boxActions => 'Box actions';

	/// en: 'Boxes & Lock Menu'
	String get boxesAndLockMenu => 'Boxes & Lock Menu';

	/// en: 'Open Existing…'
	String get openExistingEllipsis => 'Open Existing…';

	/// en: 'Open Existing Box'
	String get openExistingBox => 'Open Existing Box';

	/// en: 'Lock All ($count)'
	String lockAll({required Object count}) => 'Lock All (${count})';

	/// en: 'Switch Box'
	String get switchBox => 'Switch Box';

	late final Translations$workspace$welcome$en welcome = Translations$workspace$welcome$en._(_root);
	late final Translations$workspace$menu$en menu = Translations$workspace$menu$en._(_root);

	/// en: 'Create a box first to import files.'
	String get createBoxFirstToImport => 'Create a box first to import files.';

	late final Translations$workspace$moveToBox$en moveToBox = Translations$workspace$moveToBox$en._(_root);

	/// en: 'Unable to Load Vault'
	String get loadVaultError => 'Unable to Load Vault';
}

// Path: app.errors
class Translations$app$errors$en {
	Translations$app$errors$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Incorrect password.'
	String get incorrectPassword => 'Incorrect password.';

	/// en: 'Unlock this box first.'
	String get boxLocked => 'Unlock this box first.';

	/// en: 'Box could not be found.'
	String get boxNotFound => 'Box could not be found.';

	/// en: 'Biometric authentication failed.'
	String get biometricAuthFailed => 'Biometric authentication failed.';
}

// Path: app.common
class Translations$app$common$en {
	Translations$app$common$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Cancel'
	String get cancel => 'Cancel';

	/// en: 'Save'
	String get save => 'Save';

	/// en: 'Create'
	String get create => 'Create';

	/// en: 'Rename'
	String get rename => 'Rename';

	/// en: 'Rename…'
	String get renameEllipsis => 'Rename…';

	/// en: 'Delete'
	String get delete => 'Delete';

	/// en: 'Done'
	String get done => 'Done';

	/// en: 'Back'
	String get back => 'Back';

	/// en: 'Close'
	String get close => 'Close';

	/// en: 'Retry'
	String get retry => 'Retry';

	/// en: 'All'
	String get all => 'All';

	/// en: 'Off'
	String get off => 'Off';

	/// en: 'Available'
	String get available => 'Available';

	/// en: 'Unavailable'
	String get unavailable => 'Unavailable';

	/// en: '—'
	String get unknownDash => '—';

	/// en: 'Box'
	String get boxFallback => 'Box';

	/// en: 'Locked Box'
	String get lockedBox => 'Locked Box';

	/// en: 'Export'
	String get export => 'Export';

	/// en: 'Export…'
	String get exportEllipsis => 'Export…';

	/// en: 'Share'
	String get share => 'Share';

	/// en: 'Open'
	String get open => 'Open';

	/// en: 'Info'
	String get info => 'Info';

	/// en: 'Move'
	String get move => 'Move';

	/// en: 'Name'
	String get name => 'Name';

	/// en: 'Size'
	String get size => 'Size';

	/// en: 'Dimensions'
	String get dimensions => 'Dimensions';

	/// en: '$width × $height'
	String dimensionsFormat({required Object width, required Object height}) => '${width} × ${height}';

	/// en: 'Format'
	String get format => 'Format';

	/// en: 'Duration'
	String get duration => 'Duration';

	/// en: 'Type'
	String get type => 'Type';

	/// en: 'Password'
	String get password => 'Password';

	/// en: 'Settings'
	String get settings => 'Settings';

	/// en: 'Show Sidebar'
	String get showSidebar => 'Show Sidebar';

	/// en: 'Hide Sidebar'
	String get hideSidebar => 'Hide Sidebar';

	/// en: 'New Folder'
	String get newFolder => 'New Folder';

	/// en: 'Folder Name'
	String get folderName => 'Folder Name';

	/// en: 'New Collection'
	String get newCollection => 'New Collection';

	/// en: 'Collection Name'
	String get collectionName => 'Collection Name';

	/// en: 'Collections'
	String get collections => 'Collections';

	/// en: 'Box Settings'
	String get boxSettings => 'Box Settings';

	/// en: 'Lock Box'
	String get lockBox => 'Lock Box';

	/// en: 'New Box'
	String get newBox => 'New Box';

	/// en: 'Unlock'
	String get unlock => 'Unlock';

	/// en: 'Encryption'
	String get encryption => 'Encryption';

	/// en: 'Photo Library'
	String get photoLibrary => 'Photo Library';

	/// en: 'Camera'
	String get camera => 'Camera';

	/// en: 'Files'
	String get files => 'Files';

	/// en: ' › '
	String get breadcrumbSeparator => ' › ';

	/// en: '$current / $total'
	String indexCounter({required Object current, required Object total}) => '${current} / ${total}';

	/// en: '${rate}×'
	String rateFormat({required Object rate}) => '${rate}×';
}

// Path: app.localDevice
class Translations$app$localDevice$en {
	Translations$app$localDevice$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'On This Device'
	String get device => 'On This Device';

	/// en: 'On This Mac'
	String get mac => 'On This Mac';

	/// en: 'On This iPad'
	String get iPad => 'On This iPad';

	/// en: 'On This iPhone'
	String get iPhone => 'On This iPhone';

	/// en: 'On This Tablet'
	String get tablet => 'On This Tablet';

	/// en: 'On This Phone'
	String get phone => 'On This Phone';

	/// en: 'On This PC'
	String get pc => 'On This PC';

	/// en: 'On This Computer'
	String get computer => 'On This Computer';
}

// Path: app.biometry
class Translations$app$biometry$en {
	Translations$app$biometry$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Face ID'
	String get faceId => 'Face ID';

	/// en: 'Touch ID'
	String get touchId => 'Touch ID';

	/// en: 'Optic ID'
	String get opticId => 'Optic ID';

	/// en: 'Fingerprint'
	String get fingerprint => 'Fingerprint';

	/// en: 'Face Unlock'
	String get faceUnlock => 'Face Unlock';

	/// en: 'Windows Hello'
	String get windowsHello => 'Windows Hello';

	/// en: 'Biometrics'
	String get generic => 'Biometrics';
}

// Path: app.storage
class Translations$app$storage$en {
	Translations$app$storage$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'iCloud'
	String get iCloud => 'iCloud';

	/// en: 'Synced Folder'
	String get syncedFolder => 'Synced Folder';
}

// Path: app.unlockPolicy
class Translations$app$unlockPolicy$en {
	Translations$app$unlockPolicy$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Password'
	String get password => 'Password';

	/// en: '$biometry · Password'
	String biometricOrPassword({required Object biometry}) => '${biometry} · Password';
}

// Path: app.sort
class Translations$app$sort$en {
	Translations$app$sort$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Newest'
	String get newest => 'Newest';

	/// en: 'Oldest'
	String get oldest => 'Oldest';

	/// en: 'Recently Viewed'
	String get recentlyViewed => 'Recently Viewed';

	/// en: 'Name A–Z'
	String get nameAsc => 'Name A–Z';

	/// en: 'Name Z–A'
	String get nameDesc => 'Name Z–A';

	/// en: 'Size'
	String get largest => 'Size';

	/// en: 'Manual'
	String get manual => 'Manual';
}

// Path: app.progress
class Translations$app$progress$en {
	Translations$app$progress$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Stopping ($completed of $total saved)…'
	String stopping({required Object completed, required Object total}) => 'Stopping (${completed} of ${total} saved)…';

	/// en: 'Encrypting $current of $total…'
	String encrypting({required Object current, required Object total}) => 'Encrypting ${current} of ${total}…';
}

// Path: boxBrowser.dropZone
class Translations$boxBrowser$dropZone$en {
	Translations$boxBrowser$dropZone$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Drop to Encrypt in $boxName'
	String title({required Object boxName}) => 'Drop to Encrypt in ${boxName}';

	/// en: 'Drop onto a folder tile to file directly, or here for the current view.'
	String get subtitle => 'Drop onto a folder tile to file directly, or here for the current view.';
}

// Path: boxBrowser.filters
class Translations$boxBrowser$filters$en {
	Translations$boxBrowser$filters$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Photos'
	String get photos => 'Photos';

	/// en: 'Videos'
	String get videos => 'Videos';

	/// en: 'Audio'
	String get audio => 'Audio';

	/// en: 'Comics'
	String get comics => 'Comics';
}

// Path: boxBrowser.search
class Translations$boxBrowser$search$en {
	Translations$boxBrowser$search$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Search box…'
	String get hint => 'Search box…';

	/// en: 'Clear search'
	String get clear => 'Clear search';

	/// en: 'Search'
	String get label => 'Search';

	/// en: 'Close search'
	String get close => 'Close search';
}

// Path: boxBrowser.deleteCollectionConfirm
class Translations$boxBrowser$deleteCollectionConfirm$en {
	Translations$boxBrowser$deleteCollectionConfirm$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Delete "$name"?'
	String title({required Object name}) => 'Delete "${name}"?';

	/// en: 'Items remain in the box.'
	String get message => 'Items remain in the box.';
}

// Path: boxBrowser.deleteNamedConfirm
class Translations$boxBrowser$deleteNamedConfirm$en {
	Translations$boxBrowser$deleteNamedConfirm$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Delete "$name"?'
	String title({required Object name}) => 'Delete "${name}"?';

	/// en: 'This folder and all nested contents will be permanently removed.'
	String get folderMessage => 'This folder and all nested contents will be permanently removed.';

	/// en: 'This item will be permanently removed from the box.'
	String get itemMessage => 'This item will be permanently removed from the box.';
}

// Path: boxSettings.sections
class Translations$boxSettings$sections$en {
	Translations$boxSettings$sections$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'GENERAL'
	String get general => 'GENERAL';

	/// en: 'SECURITY'
	String get security => 'SECURITY';
}

// Path: boxSettings.deleteBoxConfirm
class Translations$boxSettings$deleteBoxConfirm$en {
	Translations$boxSettings$deleteBoxConfirm$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Delete "$boxName"?'
	String title({required Object boxName}) => 'Delete "${boxName}"?';

	/// en: 'Permanently deletes this encrypted box and all items inside. This cannot be undone.'
	String get message => 'Permanently deletes this encrypted box and all items inside. This cannot be undone.';
}

// Path: fileViewer.backdrop
class Translations$fileViewer$backdrop$en {
	Translations$fileViewer$backdrop$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Backdrop'
	String get header => 'Backdrop';

	/// en: 'Dark'
	String get dark => 'Dark';

	/// en: 'Light'
	String get light => 'Light';

	/// en: 'Grid'
	String get grid => 'Grid';
}

// Path: fileViewer.externalLink
class Translations$fileViewer$externalLink$en {
	Translations$fileViewer$externalLink$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'External Link'
	String get title => 'External Link';

	/// en: 'This file is offline. Confirm you want to leave Tamalock to inspect: $url'
	String message({required Object url}) => 'This file is offline. Confirm you want to leave Tamalock to inspect:\n${url}';

	/// en: 'Copy URL'
	String get copyUrl => 'Copy URL';
}

// Path: mediaPlayback.clips
class Translations$mediaPlayback$clips$en {
	Translations$mediaPlayback$clips$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Mark $time'
	String markDefault({required Object time}) => 'Mark ${time}';

	/// en: 'Clip $number'
	String rangeDefault({required Object number}) => 'Clip ${number}';

	/// en: 'CLIPS'
	String get header => 'CLIPS';

	/// en: 'Loop'
	String get loop => 'Loop';

	/// en: 'A–B'
	String get ab => 'A–B';

	/// en: 'A–B $range'
	String abRange({required Object range}) => 'A–B ${range}';

	/// en: 'End A–B'
	String get endAb => 'End A–B';

	/// en: 'Clip'
	String get clip => 'Clip';
}

// Path: mediaPlayback.nowPlaying
class Translations$mediaPlayback$nowPlaying$en {
	Translations$mediaPlayback$nowPlaying$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Tamalock Audio'
	String get privacyTitle => 'Tamalock Audio';

	/// en: 'Encrypted Vault'
	String get privacyArtist => 'Encrypted Vault';
}

// Path: mediaPlayback.repeat
class Translations$mediaPlayback$repeat$en {
	Translations$mediaPlayback$repeat$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'off'
	String get off => 'off';

	/// en: 'all'
	String get all => 'all';

	/// en: 'one'
	String get one => 'one';

	/// en: 'Repeat: $mode'
	String label({required Object mode}) => 'Repeat: ${mode}';
}

// Path: mediaPlayback.audio
class Translations$mediaPlayback$audio$en {
	Translations$mediaPlayback$audio$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: '${minutes}m'
	String sleepTimerBadge({required Object minutes}) => '${minutes}m';

	/// en: 'Shuffle'
	String get shuffle => 'Shuffle';

	/// en: 'Previous Track'
	String get previousTrack => 'Previous Track';

	/// en: 'Next Track'
	String get nextTrack => 'Next Track';

	/// en: 'Up Next'
	String get upNext => 'Up Next';

	/// en: 'Sleep Timer'
	String get sleepTimer => 'Sleep Timer';

	/// en: '$minutes min'
	String sleepTimerMinutes({required Object minutes}) => '${minutes} min';

	/// en: 'Sleep Timer (15m)'
	String get sleepTimer15 => 'Sleep Timer (15m)';

	/// en: 'Cancel Sleep Timer'
	String get cancelSleepTimer => 'Cancel Sleep Timer';

	/// en: 'On-device transcription is not available on this device.'
	String get transcriptionUnavailable => 'On-device transcription is not available on this device.';

	/// en: '(one) {$duration · $count Clip} (other) {$duration · $count Clips}'
	String summary({required num count, required Object duration}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(count,
		one: '${duration} · ${count} Clip',
		other: '${duration} · ${count} Clips',
	);
}

// Path: mediaPlayback.video
class Translations$mediaPlayback$video$en {
	Translations$mediaPlayback$video$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Track $id'
	String embeddedTrackFallback({required Object id}) => 'Track ${id}';

	/// en: 'EMB'
	String get embeddedBadge => 'EMB';

	/// en: 'Audio $id'
	String embeddedAudioFallback({required Object id}) => 'Audio ${id}';

	/// en: 'Subtitles'
	String get subtitlesFallback => 'Subtitles';

	/// en: 'Previous Video'
	String get previousVideo => 'Previous Video';

	/// en: 'Back 10s'
	String get back10s => 'Back 10s';

	/// en: 'Pause'
	String get pause => 'Pause';

	/// en: 'Play'
	String get play => 'Play';

	/// en: 'Forward 10s'
	String get forward10s => 'Forward 10s';

	/// en: 'Next Video'
	String get nextVideo => 'Next Video';

	/// en: 'Delete Video?'
	String get deleteTitle => 'Delete Video?';

	/// en: '"$name" will be permanently removed from this box.'
	String deleteMessage({required Object name}) => '"${name}" will be permanently removed from this box.';

	/// en: 'Import an .srt, .vtt, or .ass subtitle track below.'
	String get importSubtitleHint => 'Import an .srt, .vtt, or .ass subtitle track below.';

	/// en: '2×'
	String get fastForward2x => '2×';

	/// en: '+${seconds}s'
	String seekForward({required Object seconds}) => '+${seconds}s';

	/// en: '${seconds}s'
	String seekBackward({required Object seconds}) => '${seconds}s';

	/// en: '(one) {$count Clip} (other) {$count Clips}'
	String clipCount({required num count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(count,
		one: '${count} Clip',
		other: '${count} Clips',
	);

	/// en: '(one) {$count Track} (other) {$count Tracks}'
	String trackCount({required num count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(count,
		one: '${count} Track',
		other: '${count} Tracks',
	);
}

// Path: photoViewer.exif
class Translations$photoViewer$exif$en {
	Translations$photoViewer$exif$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Date'
	String get date => 'Date';

	/// en: 'Camera'
	String get camera => 'Camera';

	/// en: 'Lens'
	String get lens => 'Lens';

	/// en: 'Aperture'
	String get aperture => 'Aperture';

	/// en: 'Shutter'
	String get shutter => 'Shutter';

	/// en: 'ISO'
	String get iso => 'ISO';
}

// Path: photoViewer.vision
class Translations$photoViewer$vision$en {
	Translations$photoViewer$vision$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Unable to locate image bounds.'
	String get boundsNotFound => 'Unable to locate image bounds.';

	/// en: 'No image bytes available for VisionKit.'
	String get noImageBytes => 'No image bytes available for VisionKit.';

	/// en: 'No liftable subjects detected.'
	String get noSubjects => 'No liftable subjects detected.';

	/// en: 'No selectable text detected.'
	String get noText => 'No selectable text detected.';

	/// en: 'VisionKit requires a supported Apple device.'
	String get unsupported => 'VisionKit requires a supported Apple device.';

	/// en: 'Could not analyze image with VisionKit.'
	String get analyzeFailed => 'Could not analyze image with VisionKit.';
}

// Path: settings.categories
class Translations$settings$categories$en {
	Translations$settings$categories$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'General'
	String get general => 'General';

	/// en: 'Security'
	String get security => 'Security';

	/// en: 'About'
	String get about => 'About';
}

// Path: settings.sections
class Translations$settings$sections$en {
	Translations$settings$sections$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'GENERAL'
	String get general => 'GENERAL';

	/// en: 'SECURITY'
	String get security => 'SECURITY';

	/// en: 'ABOUT'
	String get about => 'ABOUT';
}

// Path: settings.appearance
class Translations$settings$appearance$en {
	Translations$settings$appearance$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Appearance'
	String get title => 'Appearance';

	/// en: 'System'
	String get system => 'System';

	/// en: 'Dark'
	String get dark => 'Dark';

	/// en: 'Light'
	String get light => 'Light';
}

// Path: settings.glassStyle
class Translations$settings$glassStyle$en {
	Translations$settings$glassStyle$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Glass Style'
	String get title => 'Glass Style';

	/// en: 'Clear'
	String get clear => 'Clear';

	/// en: 'Regular'
	String get regular => 'Regular';
}

// Path: settings.deleteOriginals
class Translations$settings$deleteOriginals$en {
	Translations$settings$deleteOriginals$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Delete Originals After Import'
	String get title => 'Delete Originals After Import';

	/// en: 'Moves Photos to Recently Deleted'
	String get subtitle => 'Moves Photos to Recently Deleted';
}

// Path: settings.syncedFolder
class Translations$settings$syncedFolder$en {
	Translations$settings$syncedFolder$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Synced Folder'
	String get title => 'Synced Folder';

	/// en: 'Syncthing, OneDrive, Nextcloud, or iCloud Drive'
	String get subtitleUnset => 'Syncthing, OneDrive, Nextcloud, or iCloud Drive';

	/// en: 'Change'
	String get change => 'Change';

	/// en: 'Choose…'
	String get choose => 'Choose…';

	/// en: 'Disconnect Synced Folder'
	String get disconnect => 'Disconnect Synced Folder';
}

// Path: settings.iCloud
class Translations$settings$iCloud$en {
	Translations$settings$iCloud$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'iCloud'
	String get title => 'iCloud';
}

// Path: settings.lockOnBackground
class Translations$settings$lockOnBackground$en {
	Translations$settings$lockOnBackground$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Lock on Background'
	String get title => 'Lock on Background';
}

// Path: settings.lockOnFold
class Translations$settings$lockOnFold$en {
	Translations$settings$lockOnFold$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Lock on Fold'
	String get title => 'Lock on Fold';

	/// en: 'Locks boxes when folding shut to cover display'
	String get subtitle => 'Locks boxes when folding shut to cover display';
}

// Path: settings.blockScreenshots
class Translations$settings$blockScreenshots$en {
	Translations$settings$blockScreenshots$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Block Screenshots & Capture'
	String get title => 'Block Screenshots & Capture';

	/// en: 'Hides window from screenshots, screen sharing, and task switcher'
	String get subtitle => 'Hides window from screenshots, screen sharing, and task switcher';
}

// Path: settings.lockScreenMedia
class Translations$settings$lockScreenMedia$en {
	Translations$settings$lockScreenMedia$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Show Media Info on Lock Screen'
	String get title => 'Show Media Info on Lock Screen';

	/// en: 'Redacts audio titles & artwork when off'
	String get subtitle => 'Redacts audio titles & artwork when off';
}

// Path: settings.keyDerivation
class Translations$settings$keyDerivation$en {
	Translations$settings$keyDerivation$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Key Derivation'
	String get title => 'Key Derivation';

	/// en: 'Argon2id + ML-KEM-1024'
	String get value => 'Argon2id + ML-KEM-1024';
}

// Path: settings.biometrics
class Translations$settings$biometrics$en {
	Translations$settings$biometrics$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Biometrics'
	String get title => 'Biometrics';

	/// en: '$biometry · Hybrid PQ'
	String hybridValue({required Object biometry}) => '${biometry} · Hybrid PQ';
}

// Path: settings.acknowledgements
class Translations$settings$acknowledgements$en {
	Translations$settings$acknowledgements$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Acknowledgements'
	String get title => 'Acknowledgements';

	/// en: 'Aidoku'
	String get value => 'Aidoku';
}

// Path: settings.version
class Translations$settings$version$en {
	Translations$settings$version$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Version'
	String get title => 'Version';

	/// en: 'Tamalock 0.5.3'
	String get value => 'Tamalock 0.5.3';
}

// Path: vault.errors
class Translations$vault$errors$en {
	Translations$vault$errors$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Box $boxId was removed during unlock.'
	String boxRemovedDuringUnlock({required Object boxId}) => 'Box ${boxId} was removed during unlock.';

	/// en: 'Box $boxId not found.'
	String boxNotFound({required Object boxId}) => 'Box ${boxId} not found.';

	/// en: 'Item $itemId not found.'
	String itemNotFound({required Object itemId}) => 'Item ${itemId} not found.';

	/// en: 'Cannot move a folder into itself.'
	String get moveFolderIntoSelf => 'Cannot move a folder into itself.';

	/// en: 'Cannot move a folder into one of its subfolders.'
	String get moveFolderIntoSubfolder => 'Cannot move a folder into one of its subfolders.';

	/// en: 'Subtitle file exceeds maximum allowed size (10 MiB).'
	String get subtitleTooLarge => 'Subtitle file exceeds maximum allowed size (10 MiB).';

	/// en: 'Refusing to read missing, symlinked, or non-regular subtitle file: $message'
	String subtitleUnreadable({required Object message}) => 'Refusing to read missing, symlinked, or non-regular subtitle file: ${message}';

	/// en: 'PDF document exceeds maximum safe size (256 MiB).'
	String get pdfTooLarge => 'PDF document exceeds maximum safe size (256 MiB).';

	/// en: 'Unable to open PDF document.'
	String get pdfOpenFailed => 'Unable to open PDF document.';

	/// en: 'Comic archive exceeds maximum safe size (256 MiB).'
	String get comicTooLarge => 'Comic archive exceeds maximum safe size (256 MiB).';

	/// en: 'Failed to render PDF page $pageIndex.'
	String pdfRenderFailed({required Object pageIndex}) => 'Failed to render PDF page ${pageIndex}.';
}

// Path: workspace.welcome
class Translations$workspace$welcome$en {
	Translations$workspace$welcome$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Post-quantum encrypted storage for photos, videos, audio, and manga.'
	String get subtitle => 'Post-quantum encrypted storage for photos, videos, audio, and manga.';
}

// Path: workspace.menu
class Translations$workspace$menu$en {
	Translations$workspace$menu$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Settings…'
	String get settingsEllipsis => 'Settings…';

	/// en: 'File'
	String get file => 'File';

	/// en: 'New Box…'
	String get newBoxEllipsis => 'New Box…';

	/// en: 'Lock All Boxes'
	String get lockAllBoxes => 'Lock All Boxes';

	/// en: 'View'
	String get view => 'View';

	/// en: 'Toggle Sidebar'
	String get toggleSidebar => 'Toggle Sidebar';

	/// en: 'Search Box'
	String get searchBox => 'Search Box';
}

// Path: workspace.moveToBox
class Translations$workspace$moveToBox$en {
	Translations$workspace$moveToBox$en._(this._root);

	final Translations _root; // ignore: unused_field

	// Translations

	/// en: 'Move to "$boxName"?'
	String title({required Object boxName}) => 'Move to "${boxName}"?';

	/// en: 'Items will be re-encrypted in "$boxName" and removed from the source box.'
	String message({required Object boxName}) => 'Items will be re-encrypted in "${boxName}" and removed from the source box.';
}

/// The flat map containing all translations for locale <en>.
/// Only for edge cases! For simple maps, use the map function of this library.
///
/// The Dart AOT compiler has issues with very large switch statements,
/// so the map is split into smaller functions (512 entries each).
extension on Translations {
	dynamic _flatMapFunction(String path) {
		return switch (path) {
			'app.appName' => 'Tamalock',
			'app.errors.incorrectPassword' => 'Incorrect password.',
			'app.errors.boxLocked' => 'Unlock this box first.',
			'app.errors.boxNotFound' => 'Box could not be found.',
			'app.errors.biometricAuthFailed' => 'Biometric authentication failed.',
			'app.common.cancel' => 'Cancel',
			'app.common.save' => 'Save',
			'app.common.create' => 'Create',
			'app.common.rename' => 'Rename',
			'app.common.renameEllipsis' => 'Rename…',
			'app.common.delete' => 'Delete',
			'app.common.done' => 'Done',
			'app.common.back' => 'Back',
			'app.common.close' => 'Close',
			'app.common.retry' => 'Retry',
			'app.common.all' => 'All',
			'app.common.off' => 'Off',
			'app.common.available' => 'Available',
			'app.common.unavailable' => 'Unavailable',
			'app.common.unknownDash' => '—',
			'app.common.boxFallback' => 'Box',
			'app.common.lockedBox' => 'Locked Box',
			'app.common.export' => 'Export',
			'app.common.exportEllipsis' => 'Export…',
			'app.common.share' => 'Share',
			'app.common.open' => 'Open',
			'app.common.info' => 'Info',
			'app.common.move' => 'Move',
			'app.common.name' => 'Name',
			'app.common.size' => 'Size',
			'app.common.dimensions' => 'Dimensions',
			'app.common.dimensionsFormat' => ({required Object width, required Object height}) => '${width} × ${height}',
			'app.common.format' => 'Format',
			'app.common.duration' => 'Duration',
			'app.common.type' => 'Type',
			'app.common.password' => 'Password',
			'app.common.settings' => 'Settings',
			'app.common.showSidebar' => 'Show Sidebar',
			'app.common.hideSidebar' => 'Hide Sidebar',
			'app.common.newFolder' => 'New Folder',
			'app.common.folderName' => 'Folder Name',
			'app.common.newCollection' => 'New Collection',
			'app.common.collectionName' => 'Collection Name',
			'app.common.collections' => 'Collections',
			'app.common.boxSettings' => 'Box Settings',
			'app.common.lockBox' => 'Lock Box',
			'app.common.newBox' => 'New Box',
			'app.common.unlock' => 'Unlock',
			'app.common.encryption' => 'Encryption',
			'app.common.photoLibrary' => 'Photo Library',
			'app.common.camera' => 'Camera',
			'app.common.files' => 'Files',
			'app.common.breadcrumbSeparator' => ' › ',
			'app.common.indexCounter' => ({required Object current, required Object total}) => '${current} / ${total}',
			'app.common.rateFormat' => ({required Object rate}) => '${rate}×',
			'app.localDevice.device' => 'On This Device',
			'app.localDevice.mac' => 'On This Mac',
			'app.localDevice.iPad' => 'On This iPad',
			'app.localDevice.iPhone' => 'On This iPhone',
			'app.localDevice.tablet' => 'On This Tablet',
			'app.localDevice.phone' => 'On This Phone',
			'app.localDevice.pc' => 'On This PC',
			'app.localDevice.computer' => 'On This Computer',
			'app.biometry.faceId' => 'Face ID',
			'app.biometry.touchId' => 'Touch ID',
			'app.biometry.opticId' => 'Optic ID',
			'app.biometry.fingerprint' => 'Fingerprint',
			'app.biometry.faceUnlock' => 'Face Unlock',
			'app.biometry.windowsHello' => 'Windows Hello',
			'app.biometry.generic' => 'Biometrics',
			'app.storage.iCloud' => 'iCloud',
			'app.storage.syncedFolder' => 'Synced Folder',
			'app.unlockPolicy.password' => 'Password',
			'app.unlockPolicy.biometricOrPassword' => ({required Object biometry}) => '${biometry} · Password',
			'app.sort.newest' => 'Newest',
			'app.sort.oldest' => 'Oldest',
			'app.sort.recentlyViewed' => 'Recently Viewed',
			'app.sort.nameAsc' => 'Name A–Z',
			'app.sort.nameDesc' => 'Name Z–A',
			'app.sort.largest' => 'Size',
			'app.sort.manual' => 'Manual',
			'app.progress.stopping' => ({required Object completed, required Object total}) => 'Stopping (${completed} of ${total} saved)…',
			'app.progress.encrypting' => ({required Object current, required Object total}) => 'Encrypting ${current} of ${total}…',
			'boxAuth.createBox' => 'Create Box',
			'boxAuth.enterBoxName' => 'Enter a box name',
			'boxAuth.passwordTooShort' => 'Password must be at least 6 characters',
			'boxAuth.storageLocationLabel' => ({required Object locationLabel}) => 'Storage location: ${locationLabel}',
			'boxAuth.boxLocked' => 'Box Locked',
			'boxAuth.viewContents' => 'View Contents',
			'boxAuth.enableBiometry' => ({required Object biometry}) => 'Enable ${biometry}',
			'boxBrowser.dropZone.title' => ({required Object boxName}) => 'Drop to Encrypt in ${boxName}',
			'boxBrowser.dropZone.subtitle' => 'Drop onto a folder tile to file directly, or here for the current view.',
			'boxBrowser.filters.photos' => 'Photos',
			'boxBrowser.filters.videos' => 'Videos',
			'boxBrowser.filters.audio' => 'Audio',
			'boxBrowser.filters.comics' => 'Comics',
			'boxBrowser.search.hint' => 'Search box…',
			'boxBrowser.search.clear' => 'Clear search',
			'boxBrowser.search.label' => 'Search',
			'boxBrowser.search.close' => 'Close search',
			'boxBrowser.filterAndSort' => 'Filter & Sort',
			'boxBrowser.more' => 'More',
			'boxBrowser.sortHeader' => 'Sort',
			'boxBrowser.filterHeader' => 'Filter',
			'boxBrowser.moreCollections' => 'More Collections',
			'boxBrowser.renameNamed' => ({required Object name}) => 'Rename "${name}"…',
			'boxBrowser.deleteNamed' => ({required Object name}) => 'Delete "${name}"',
			'boxBrowser.collectionLabel' => ({required Object label}) => 'Collection: ${label}',
			'boxBrowser.unableToLoadItems' => 'Unable to Load Items',
			'boxBrowser.emptyFolder' => 'Empty Folder',
			'boxBrowser.emptyBox' => 'Empty Box',
			'boxBrowser.dropOrPasteHere' => 'Drop or paste files here',
			'boxBrowser.noClipboardContent' => 'No image or file on clipboard.',
			'boxBrowser.duplicatesSkipped' => ({required num count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(count, one: 'Already in this box.', other: '${count} duplicates skipped.', ), 
			'boxBrowser.importedWithDuplicates' => ({required num count, required Object importedCount}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(count, one: 'Imported ${importedCount} · ${count} duplicate skipped.', other: 'Imported ${importedCount} · ${count} duplicates skipped.', ), 
			'boxBrowser.renameCollection' => 'Rename Collection',
			'boxBrowser.deleteCollectionConfirm.title' => ({required Object name}) => 'Delete "${name}"?',
			'boxBrowser.deleteCollectionConfirm.message' => 'Items remain in the box.',
			'boxBrowser.deleteSelectedTitle' => ({required num count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(count, one: 'Delete ${count} Item?', other: 'Delete ${count} Items?', ), 
			'boxBrowser.deleteSelectedMessage' => 'Selected items and nested folder contents will be permanently removed.',
			'boxBrowser.select' => 'Select',
			'boxBrowser.deselect' => 'Deselect',
			'boxBrowser.selectNamed' => ({required Object name}) => 'Select ${name}',
			'boxBrowser.deselectNamed' => ({required Object name}) => 'Deselect ${name}',
			'boxBrowser.moveToFront' => 'Move to Front',
			'boxBrowser.deleteNamedConfirm.title' => ({required Object name}) => 'Delete "${name}"?',
			'boxBrowser.deleteNamedConfirm.folderMessage' => 'This folder and all nested contents will be permanently removed.',
			'boxBrowser.deleteNamedConfirm.itemMessage' => 'This item will be permanently removed from the box.',
			'boxBrowser.boxRoot' => 'Box Root',
			'boxBrowser.noCollectionsYet' => 'No collections yet',
			'boxBrowser.moveSelectedItems' => 'Move selected items',
			'boxBrowser.moveItemsHeader' => ({required num count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(count, one: 'Move ${count} Item', other: 'Move ${count} Items', ), 
			'boxBrowser.assignCollections' => 'Assign collections',
			'boxBrowser.exportSelected' => 'Export selected',
			'boxBrowser.deleteSelected' => 'Delete selected',
			'boxBrowser.selectedCount' => ({required Object count}) => '${count} Selected',
			'boxBrowser.importOrNewFolder' => 'Import or New Folder',
			'boxBrowser.paste' => 'Paste',
			'boxSettings.sections.general' => 'GENERAL',
			'boxSettings.sections.security' => 'SECURITY',
			'boxSettings.renameBox' => 'Rename Box',
			'boxSettings.boxName' => 'Box Name',
			'boxSettings.location' => 'Location',
			'boxSettings.changePassword' => 'Change Password',
			'boxSettings.currentPassword' => 'Current Password',
			'boxSettings.newPassword' => 'New Password',
			'boxSettings.confirmPassword' => 'Confirm Password',
			'boxSettings.updatePassword' => 'Update Password',
			'boxSettings.passwordUpdated' => 'Password updated',
			'boxSettings.enterCurrentPassword' => 'Enter your current password.',
			'boxSettings.newPasswordTooShort' => 'New password must be at least 6 characters.',
			'boxSettings.passwordsDoNotMatch' => 'Passwords do not match.',
			'boxSettings.encryptionValue' => 'Post-Quantum',
			'boxSettings.exportBox' => 'Export Box',
			'boxSettings.deleteBox' => 'Delete Box',
			'boxSettings.deleteBoxConfirm.title' => ({required Object boxName}) => 'Delete "${boxName}"?',
			'boxSettings.deleteBoxConfirm.message' => 'Permanently deletes this encrypted box and all items inside. This cannot be undone.',
			'fileViewer.backdrop.header' => 'Backdrop',
			'fileViewer.backdrop.dark' => 'Dark',
			'fileViewer.backdrop.light' => 'Light',
			'fileViewer.backdrop.grid' => 'Grid',
			'fileViewer.renameTitle' => 'Rename File',
			'fileViewer.deleteTitle' => 'Delete File?',
			'fileViewer.deleteMessage' => ({required Object name}) => '"${name}" will be permanently removed from this box.',
			'fileViewer.externalLink.title' => 'External Link',
			'fileViewer.externalLink.message' => ({required Object url}) => 'This file is offline. Confirm you want to leave Tamalock to inspect:\n${url}',
			'fileViewer.externalLink.copyUrl' => 'Copy URL',
			'fileViewer.infoLabel' => ({required Object name}) => '${name} info',
			'fileViewer.metaSummary' => ({required Object size, required Object ext}) => '${size} · ${ext}',
			'fileViewer.fileFallbackFormat' => 'FILE',
			'fileViewer.preview' => 'Preview',
			'fileViewer.raw' => 'Raw',
			'fileViewer.findInFile' => 'Find in File',
			'fileViewer.findInFileHint' => 'Find in file…',
			'fileViewer.fileOptions' => 'File Options',
			'fileViewer.wordWrap' => 'Word Wrap',
			'fileViewer.disableWordWrap' => 'Disable Word Wrap',
			'fileViewer.matchZero' => '0',
			'fileViewer.previousMatch' => 'Previous Match',
			'fileViewer.nextMatch' => 'Next Match',
			'fileViewer.closeFind' => 'Close Find',
			'fileViewer.exceedsPreviewLimit' => ({required Object size}) => '${size} exceeds the 16 MiB in-RAM preview limit.',
			'fileViewer.invalidInlineSvg' => 'Invalid inline SVG',
			'fileViewer.externalMediaBlocked' => 'External media blocked',
			'mangaReader.pageLoadFailed' => ({required Object page}) => 'Failed to load page ${page}',
			'mangaReader.pageDecodeFailed' => 'Unable to decrypt or decode this page.',
			'mangaReader.pagesRange' => ({required Object totalPages}) => 'Pages 1–${totalPages}',
			'mangaReader.pageFallback' => ({required Object page}) => 'Page ${page}',
			'mangaReader.openArchiveFailed' => 'Unable to open comic archive.',
			'mediaGallery.playItem' => ({required Object title}) => 'Play ${title}',
			'mediaPlayback.clips.markDefault' => ({required Object time}) => 'Mark ${time}',
			'mediaPlayback.clips.rangeDefault' => ({required Object number}) => 'Clip ${number}',
			'mediaPlayback.clips.header' => 'CLIPS',
			'mediaPlayback.clips.loop' => 'Loop',
			'mediaPlayback.clips.ab' => 'A–B',
			'mediaPlayback.clips.abRange' => ({required Object range}) => 'A–B ${range}',
			'mediaPlayback.clips.endAb' => 'End A–B',
			'mediaPlayback.clips.clip' => 'Clip',
			'mediaPlayback.nowPlaying.privacyTitle' => 'Tamalock Audio',
			'mediaPlayback.nowPlaying.privacyArtist' => 'Encrypted Vault',
			'mediaPlayback.repeat.off' => 'off',
			'mediaPlayback.repeat.all' => 'all',
			'mediaPlayback.repeat.one' => 'one',
			'mediaPlayback.repeat.label' => ({required Object mode}) => 'Repeat: ${mode}',
			'mediaPlayback.audio.sleepTimerBadge' => ({required Object minutes}) => '${minutes}m',
			'mediaPlayback.audio.shuffle' => 'Shuffle',
			'mediaPlayback.audio.previousTrack' => 'Previous Track',
			'mediaPlayback.audio.nextTrack' => 'Next Track',
			'mediaPlayback.audio.upNext' => 'Up Next',
			'mediaPlayback.audio.sleepTimer' => 'Sleep Timer',
			'mediaPlayback.audio.sleepTimerMinutes' => ({required Object minutes}) => '${minutes} min',
			'mediaPlayback.audio.sleepTimer15' => 'Sleep Timer (15m)',
			'mediaPlayback.audio.cancelSleepTimer' => 'Cancel Sleep Timer',
			'mediaPlayback.audio.transcriptionUnavailable' => 'On-device transcription is not available on this device.',
			'mediaPlayback.audio.summary' => ({required num count, required Object duration}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(count, one: '${duration} · ${count} Clip', other: '${duration} · ${count} Clips', ), 
			'mediaPlayback.video.embeddedTrackFallback' => ({required Object id}) => 'Track ${id}',
			'mediaPlayback.video.embeddedBadge' => 'EMB',
			'mediaPlayback.video.embeddedAudioFallback' => ({required Object id}) => 'Audio ${id}',
			'mediaPlayback.video.subtitlesFallback' => 'Subtitles',
			'mediaPlayback.video.previousVideo' => 'Previous Video',
			'mediaPlayback.video.back10s' => 'Back 10s',
			'mediaPlayback.video.pause' => 'Pause',
			'mediaPlayback.video.play' => 'Play',
			'mediaPlayback.video.forward10s' => 'Forward 10s',
			'mediaPlayback.video.nextVideo' => 'Next Video',
			'mediaPlayback.video.deleteTitle' => 'Delete Video?',
			'mediaPlayback.video.deleteMessage' => ({required Object name}) => '"${name}" will be permanently removed from this box.',
			'mediaPlayback.video.importSubtitleHint' => 'Import an .srt, .vtt, or .ass subtitle track below.',
			'mediaPlayback.video.fastForward2x' => '2×',
			'mediaPlayback.video.seekForward' => ({required Object seconds}) => '+${seconds}s',
			'mediaPlayback.video.seekBackward' => ({required Object seconds}) => '${seconds}s',
			'mediaPlayback.video.clipCount' => ({required num count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(count, one: '${count} Clip', other: '${count} Clips', ), 
			'mediaPlayback.video.trackCount' => ({required num count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(count, one: '${count} Track', other: '${count} Tracks', ), 
			'mediaPlayback.infoLabel' => ({required Object title}) => '${title} info',
			'photoViewer.detailsHeader' => 'DETAILS',
			'photoViewer.collectionsHeader' => 'COLLECTIONS',
			'photoViewer.photoFallbackFormat' => 'PHOTO',
			'photoViewer.previous' => 'Previous',
			'photoViewer.next' => 'Next',
			'photoViewer.detailsLabel' => ({required Object name}) => '${name} details',
			'photoViewer.actions' => 'Photo Actions',
			'photoViewer.rotate90' => 'Rotate 90°',
			'photoViewer.slideshow' => 'Slideshow',
			'photoViewer.stopSlideshow' => 'Stop Slideshow',
			'photoViewer.moveToFolderEllipsis' => 'Move to Folder…',
			'photoViewer.collectionsEllipsis' => 'Collections…',
			'photoViewer.listSeparator' => ', ',
			'photoViewer.exif.date' => 'Date',
			'photoViewer.exif.camera' => 'Camera',
			'photoViewer.exif.lens' => 'Lens',
			'photoViewer.exif.aperture' => 'Aperture',
			'photoViewer.exif.shutter' => 'Shutter',
			'photoViewer.exif.iso' => 'ISO',
			'photoViewer.deleteTitle' => 'Delete Photo?',
			'photoViewer.deleteMessage' => ({required Object name}) => '"${name}" will be permanently removed from this box.',
			'photoViewer.renameTitle' => 'Rename Photo',
			'photoViewer.moveTitle' => 'Move Photo',
			'photoViewer.vision.boundsNotFound' => 'Unable to locate image bounds.',
			'photoViewer.vision.noImageBytes' => 'No image bytes available for VisionKit.',
			'photoViewer.vision.noSubjects' => 'No liftable subjects detected.',
			'photoViewer.vision.noText' => 'No selectable text detected.',
			'photoViewer.vision.unsupported' => 'VisionKit requires a supported Apple device.',
			'photoViewer.vision.analyzeFailed' => 'Could not analyze image with VisionKit.',
			'settings.categories.general' => 'General',
			'settings.categories.security' => 'Security',
			'settings.categories.about' => 'About',
			'settings.sections.general' => 'GENERAL',
			'settings.sections.security' => 'SECURITY',
			'settings.sections.about' => 'ABOUT',
			'settings.appearance.title' => 'Appearance',
			'settings.appearance.system' => 'System',
			'settings.appearance.dark' => 'Dark',
			'settings.appearance.light' => 'Light',
			'settings.glassStyle.title' => 'Glass Style',
			'settings.glassStyle.clear' => 'Clear',
			'settings.glassStyle.regular' => 'Regular',
			'settings.deleteOriginals.title' => 'Delete Originals After Import',
			'settings.deleteOriginals.subtitle' => 'Moves Photos to Recently Deleted',
			'settings.syncedFolder.title' => 'Synced Folder',
			'settings.syncedFolder.subtitleUnset' => 'Syncthing, OneDrive, Nextcloud, or iCloud Drive',
			'settings.syncedFolder.change' => 'Change',
			'settings.syncedFolder.choose' => 'Choose…',
			'settings.syncedFolder.disconnect' => 'Disconnect Synced Folder',
			'settings.iCloud.title' => 'iCloud',
			'settings.lockOnBackground.title' => 'Lock on Background',
			'settings.lockOnFold.title' => 'Lock on Fold',
			'settings.lockOnFold.subtitle' => 'Locks boxes when folding shut to cover display',
			'settings.blockScreenshots.title' => 'Block Screenshots & Capture',
			'settings.blockScreenshots.subtitle' => 'Hides window from screenshots, screen sharing, and task switcher',
			'settings.lockScreenMedia.title' => 'Show Media Info on Lock Screen',
			'settings.lockScreenMedia.subtitle' => 'Redacts audio titles & artwork when off',
			'settings.encryptionValue' => 'Post-Quantum v2',
			'settings.keyDerivation.title' => 'Key Derivation',
			'settings.keyDerivation.value' => 'Argon2id + ML-KEM-1024',
			'settings.biometrics.title' => 'Biometrics',
			'settings.biometrics.hybridValue' => ({required Object biometry}) => '${biometry} · Hybrid PQ',
			'settings.acknowledgements.title' => 'Acknowledgements',
			'settings.acknowledgements.value' => 'Aidoku',
			'settings.version.title' => 'Version',
			'settings.version.value' => 'Tamalock 0.5.3',
			'shareTarget.title' => 'Save to Tamalock',
			'shareTarget.rootFolder' => 'Root',
			'shareTarget.destinationFolder' => 'Destination Folder',
			'shareTarget.noBoxesYet' => 'No Boxes Yet',
			'shareTarget.noBoxesBody' => 'Create a box in Tamalock before saving files.',
			'shareTarget.itemsReadyToEncrypt' => ({required num count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(count, one: '${count} item ready to encrypt', other: '${count} items ready to encrypt', ), 
			'shareTarget.itemCount' => ({required num count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(count, one: '${count} item', other: '${count} items', ), 
			'shareTarget.saveItems' => ({required num count}) => (_root.$meta.cardinalResolver ?? PluralResolvers.cardinal('en'))(count, one: 'Save ${count} Item', other: 'Save ${count} Items', ), 
			'vault.destination' => 'Destination',
			'vault.errors.boxRemovedDuringUnlock' => ({required Object boxId}) => 'Box ${boxId} was removed during unlock.',
			'vault.errors.boxNotFound' => ({required Object boxId}) => 'Box ${boxId} not found.',
			'vault.errors.itemNotFound' => ({required Object itemId}) => 'Item ${itemId} not found.',
			'vault.errors.moveFolderIntoSelf' => 'Cannot move a folder into itself.',
			'vault.errors.moveFolderIntoSubfolder' => 'Cannot move a folder into one of its subfolders.',
			'vault.errors.subtitleTooLarge' => 'Subtitle file exceeds maximum allowed size (10 MiB).',
			'vault.errors.subtitleUnreadable' => ({required Object message}) => 'Refusing to read missing, symlinked, or non-regular subtitle file: ${message}',
			'vault.errors.pdfTooLarge' => 'PDF document exceeds maximum safe size (256 MiB).',
			'vault.errors.pdfOpenFailed' => 'Unable to open PDF document.',
			'vault.errors.comicTooLarge' => 'Comic archive exceeds maximum safe size (256 MiB).',
			'vault.errors.pdfRenderFailed' => ({required Object pageIndex}) => 'Failed to render PDF page ${pageIndex}.',
			'vault.pdfFallbackTitle' => 'PDF',
			'vault.comicFallbackTitle' => 'Comic',
			'workspace.boxesTitle' => 'Boxes',
			'workspace.boxSettingsLabel' => ({required Object boxName}) => '${boxName} settings',
			'workspace.boxOptionsLabel' => ({required Object boxName}) => '${boxName} options',
			'workspace.searchBoxes' => 'Search Boxes',
			'workspace.boxActions' => 'Box actions',
			'workspace.boxesAndLockMenu' => 'Boxes & Lock Menu',
			'workspace.openExistingEllipsis' => 'Open Existing…',
			'workspace.openExistingBox' => 'Open Existing Box',
			'workspace.lockAll' => ({required Object count}) => 'Lock All (${count})',
			'workspace.switchBox' => 'Switch Box',
			'workspace.welcome.subtitle' => 'Post-quantum encrypted storage for photos, videos, audio, and manga.',
			'workspace.menu.settingsEllipsis' => 'Settings…',
			'workspace.menu.file' => 'File',
			'workspace.menu.newBoxEllipsis' => 'New Box…',
			'workspace.menu.lockAllBoxes' => 'Lock All Boxes',
			'workspace.menu.view' => 'View',
			'workspace.menu.toggleSidebar' => 'Toggle Sidebar',
			'workspace.menu.searchBox' => 'Search Box',
			'workspace.createBoxFirstToImport' => 'Create a box first to import files.',
			'workspace.moveToBox.title' => ({required Object boxName}) => 'Move to "${boxName}"?',
			'workspace.moveToBox.message' => ({required Object boxName}) => 'Items will be re-encrypted in "${boxName}" and removed from the source box.',
			'workspace.loadVaultError' => 'Unable to Load Vault',
			_ => null,
		};
	}
}
