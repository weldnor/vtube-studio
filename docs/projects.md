# Projects

A project is a `.vtube` file (JSON) with the node graph, its parameters and the scenes.
Projects of versions 4–7 can be opened. In version 4 projects, "Preview" and "Virtual camera" are replaced with one "Output" node on opening,
and the file changes only after saving. If "Virtual camera" was turned off with "Mute", that is not kept: "Start all" and
`uv run vtube --project` will start it. Files of versions 1–3 are left unchanged but cannot be opened: build the project again from a template.

- **Create:** on the start screen, choose a template ("Background blur", "Virtual background", "2D avatar", "3D avatar", "New Year" or "Camera only"),
  a name and a folder, and press "Create project". The project is an independent copy, the template does not change.
  Every project has a folder of its own: the name "Stream" gives `Stream/Stream.vtube`, the full path is shown under the "Folder" field.
  Projects created earlier in a shared folder open as before.
- **Open:** "Open project..." or the "Recent projects" list. In the editor, use "Open another project..." in the menu of the project name; the "vtube-studio" title
  at the top left returns to the start screen and stops the outputs.
- **Switch during a call:** open another project from the menu of the project name. If the output size and FPS are the same,
  the virtual camera stays open; if they differ, the application asks first.
- **Save:** `Ctrl+S`. A yellow dot next to the name means there is something to save; the application asks about it before closing.
- **After a crash:** the application restarts by itself and brings back the project with the latest changes and the outputs that were on.
  If there was no restart, it offers to restore the changes ("Restore") the next time the project is opened.

## Files

The application copies your models, characters, images and `.cube` tables into the `assets` folder next to the project, and scripts into `scripts`.
To move a project to another computer, [export it](#moving-to-another-computer) or copy the whole folder.

- **Add:** "Import file..." in "Add object" or in the file list of an object, a node or an event action.
  On the "Scene" tab you can simply drag files into the window from the file manager, several at once; a `.lua` file becomes the script of the selected object.
- **Choose again:** the files from `assets` are in the same lists, in the "Project" group. A file that you put there yourself
  appears the next time the list is opened. "Show in folder" opens the folder.
- **A large file** is copied and read in the background, the outputs keep working. "Cancel" cancels the import.
- **The name is taken by another file:** the application asks whether to keep both ("Keep both"), replace it ("Replace") or use the old one
  ("Use the one in the project"). "Replace" changes the file everywhere it is used, and `Ctrl+Z` does not bring it back.
- **`.gltf`** is copied with its `.bin` files and textures into a separate folder. If it refers to files outside its folder,
  save the model as `.glb`.
- **`Ctrl+Z`** removes the object but not the file: the copy stays in `assets`.
- **"The file is not in the project folder"** warns about a file that is somewhere else, for example in an old project.
  It works here but will not be found on another computer. "Copy to project" copies it into the project.

### "Assets" panel

The "Assets" tab under the scene shows the files of the project and the built-in ones, with thumbnails. A click on the tab opens and collapses the panel,
the top edge changes its height.

- **Find:** the "Models", "Avatars", "Images" and "Scripts" filters and the "Search" field. "Unused" shows the files that nothing refers to.
  The application cannot see a path that a script builds from parts, so check the scripts before deleting a file. It never deletes files itself.
- **Add:** drag a file into the "3D" or "2D" view, onto a row of the tree (a hat onto "Head") or into a field of an object. "Add to scene" does the same;
  a script is assigned to the selected object, and a `.cube` file is chosen in the "LUT" node.
- **Thumbnails** of new models are drawn only while the outputs are off, so that the video does not freeze. Until then there is an icon.

### Moving to another computer

Click the project name at the top → "Export project...". The window shows what goes into the archive, and "Export..." saves a `.zip`:
the project, all scripts and the files it uses, including those outside its folder. Unsaved changes go into the archive too, the project itself does not change.
On the other computer, unpack the archive and open the `.vtube` file.

- **"1 file was not found"** means that the project refers to a missing file. "Show …" opens that place; restore the file or choose another one.
- **"Scripts have paths of this computer"** means that a script contains the full path of a file. The application does not edit your code: replace the path with `assets/…`.
- **"Check that you may share these models"** is a reminder that the license of a model may forbid sharing.
- **"Recording of a voice"** names the samples of a [voice changer](voice.md#another-voice): whoever gets the project gets the recording.
