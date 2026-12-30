// The manual in English. The same chapters in the same order as the Polish one in Pomoc.swift, so change both together.
extension Chapter {
    static let english:[Chapter] = [
        Chapter(id:"Start",title:"Your first film in 5 minutes",lead:"This is all you need to edit and save a short film. Read the rest when you need it.",steps:[
            .init(nil,"Make a project","Tap “New project” and choose the shape of the film. For a reel choose 9:16."),
            .init(nil,"Choose films and photos","They go to the library of the project. The originals in Photos stay unchanged."),
            .init(nil,"Put them on the timeline","Tap “Add all” or add them one by one."),
            .init(nil,"Shorten the clips","Tap a clip and drag its copper edge."),
            .init(nil,"Add music","Tap the note in the menu and choose a file, or a film to take the sound from."),
            .init(nil,"Save the film","Tap “Export” in the menu. The finished film goes to Photos.")
        ],picture:"pomoc-ekran",caption:"The film, the menu under your thumb and the timeline",entries:[
            .init("arrow.uturn.backward","You cannot break anything","The left arrow undoes every change. The project saves itself.")
        ]),
        Chapter(id:"Menu",title:"Three kinds of menu",lead:"Pick the one you like: “More”, then “Menu”. When you tap a clip, a title or music, each of them shows what fits it.",picture:"pomoc-narzedzia",caption:"The “Side” menu: names appear when you hold your thumb",entries:[
            .init("circle.hexagongrid","Wheel","Tap the film and the menu opens under your finger. A tap outside or in the middle closes the wheel and deselects the clip. The copper sign in the corner opens it too."),
            .init("playpause","Middle of the wheel","When a clip is selected, the top of the middle plays and pauses. Tap lower to close the wheel. Two quick taps go to the next clip, and the wheel stays open. While the film plays, only the dimmed middle of the wheel stays. The fields come back when you pause."),
            .init("square.split.2x1","Before and after","Hold the middle of the wheel or the round button for a second. The wheel hides, and the film shows in turns without colors and effects and with them, 2 seconds each. Lift your finger to return."),
            .init("hand.point.up.left","Wheel in one move","Hold the film, slide to a tool and lift your finger. Fields that lead further open a second ring."),
            .init("hand.draw","Without lifting your thumb","Rest your finger on a field for half a second and the menu goes on. “Delete”, “Split” and “Export” work only when you lift your finger."),
            .init("dial.medium","Full wheel","Turn it on in “More”, “Menu”. Then almost everything is set on the wheel itself: pick a tool and turn your finger to change the value. The middle of the wheel goes back to the tools. Split screen, tracking, object removal and beat still open a panel."),
            .init("dot.circle.and.hand.point.up.left.fill","Corner control","Turn it on in “More”, “Menu”. A round button appears where the film meets the timeline. “Button position” lets you drag it to where your thumb is. It works like a trackpad: slide your thumb on it, and the dot moves over the wheel in the middle of the film. When you lift your thumb, the dot waits where it was. Pointing only shows a preview, and a tap confirms. A tapped field keeps its second ring open, so you can take the shortest way to it. A dial turns right away, and a tap confirms the value and lets the dot go on. Point at the center and tap to go back or close the wheel."),
            .init("sidebar.right","Side","The signs are at the edge of the film. Tap a sign, or hold and slide your thumb to a name. AI is first, “Export” is last. Push the menu to the edge of the screen to hide it."),
            .init("rectangle.bottomthird.inset.filled","Plain","The tools are in a row at the bottom of the screen."),
            .init("slider.horizontal.3","Tool panel","It opens at the bottom of the screen. The tabs at the top switch between the tools of a clip. Tap the number next to a slider to bring back the usual value."),
            .init("rectangle.split.2x1","Comparison","The sign next to the tabs in “Color” and “Effects”: hold it to see the film without changes, or tap it to split the picture in half."),
            .init("sparkle","Glass","The “Glass” slider changes how see-through the menus and panels are. At its very beginning there is no glass. The wheel has two of them: “Wheel glass” and “Panel glass”."),
            .init("hand.point.left","Hand and size","Set the wheel and the side menu for your left or right hand. The wheel has three sizes."),
            .init("circle.lefthalf.filled","Look and film background","In “More”, “Menu” you can turn on the dark look. The background around the film can be light, grey or black."),
            .init("iphone.radiowaves.left.and.right","Vibration and sound","In “More”, “Menu” choose how strong the vibration is and how loud the clicks are. The sound is off at first."),
            .init("ellipsis","Copper sign","It means that something in this tool has been changed.")
        ],example:"Brighten a clip with the wheel: tap the clip on the timeline, choose “Color”, then “Light”, and move “Exposure” to the right."),
        Chapter(id:"Library",title:"Library",lead:"All films and photos of the project wait here. Look through them and choose what goes into the film.",picture:"pomoc-biblioteka",caption:"The preview, a chosen piece and the films of the project",entries:[
            .init("play.fill","Preview","Tap a film at the bottom, then tap the picture to play it. Drag the line on the strip to move in time."),
            .init("scissors","Pieces","Drag the copper edges of the strip to make a piece. “+ Piece” adds another one from the same film."),
            .init("plus.rectangle.on.rectangle","Add to timeline","The chosen film or piece goes to the end of the timeline. “Add all” and “Pieces” add the rest at once."),
            .init("checkmark.circle","What is already on the timeline","A film on the timeline has a badge, and the parts in use have a copper line under the strip."),
            .init("sparkles","Best moments","AI chooses the pieces for you. Write what matters to you and choose the length. It sees frames only if you allow it."),
            .init("film.stack","Back to the library","The “Library” sign is in the menu when nothing is selected."),
            .init("photo","Photos","Add them the same way as films. On the timeline a photo is an ordinary clip: you can shorten it, lengthen it and color it."),
            .init("livephoto","Live Photos","Zmora asks whether to take the short film or just the photo.")
        ],example:"A long drone flight: mark three good places as pieces and tap “Pieces (3)”. The rest of the recording does not go to the timeline."),
        Chapter(id:"Presets",title:"Presets",lead:"Choose a kind of film, and Zmora finds good places in your recordings, cuts them and puts them on the timeline. It works without the internet and without AI.",entries:[
            .init("movieclapper","Where to find them","“Preset” is in the library and in the menu. Tap the cards and watch a preview made from your own films. “Build film” puts it on the timeline."),
            .init("bicycle","FPV, Downhill, Drop, Sport","Fast ones. “Downhill” has long clips and only a light blur, so the trail is easy to see. “Drop” starts calmly and explodes together with the music."),
            .init("film","Cinematic, Trailer, Calm","Slower, with dissolves or fades to black. “Cinematic” and “Trailer” have bars."),
            .init("house","Reel, Travel, Family","“Travel” and “Family” keep the order of films from the library. “Family” looks for shots with people and keeps their sound, quietly."),
            .init("rectangle.split.2x1","Before and after","Splits the screen between two films: the first and the second in the library. The next pairs follow."),
            .init("rectangle.split.3x1","Three screens","Three clips at once: one under another in a vertical film, side by side in a horizontal one. If you have fewer films, it takes different places from the same ones. The lines between them can be white or black."),
            .init("photo.on.rectangle","Slideshow, Fast slideshow, Memories, Album","For photos. The frame avoids cutting off faces. “Album” shows two or three photos at once. You can add films to them."),
            .init("photo.stack","Photos: what happens to them","From two photos up. “Mixed” changes the way every few bars, and “Burst” lands on the strongest place in the music. “Hit”: strong entrances and flashes. “Stack”: photos jump on top of each other. “Burst”: quickly one after another. “Grid”: several fields at once. “Prints”: they fall on a table. “Photo in photo”: the camera moves back. “Film strip”: it slides like film in a camera. “One by one”: calm, with slight motion."),
            .init("camera.shutter.button","Freeze frame","The film stops with a flash, as if you took a photo, and moves on."),
            .init("photo","How many photos","When the library has both films and photos, tap “How many photos” in “Extras” to change it to “More photos” or “Fewer photos”. Photos will go into the other presets too."),
            .init("camera.filters","Look","You choose the color separately, so you can combine “FPV” with the “Night” look."),
            .init("slider.horizontal.3","Extras","Turn title motion, sounds on transitions, blur and proxies on or off. The preview shows the difference right away."),
            .init("music.note","Music","Choose it before building the film, and the cuts will follow the beat. “Record” catches a track from another app. The recording is for editing only, unless you change that in the music settings."),
            .init("clock","Length and pace","Choose a ready length or set your own with the slider, and correct it to the second with − and +. With music the film ends on a beat, so it can be a little shorter or longer. It will not be longer than the music. “Faster” shortens the clips, “Calmer” makes them longer."),
            .init("hand.draw","Strip of cuts","Each color is a different film or photo, and the lines above are beats. In “Drop” move the white marker to where the music should explode."),
            .init("shuffle","Other shots","The same cuts, but with other places from your recordings. The left arrow goes back to the previous ones."),
            .init("star","Save as preset","Remembers the cuts, color and motion of your film. It does not save the films or the music.")
        ],example:"A bike descent: add the recordings, tap “Preset”, choose “Downhill”, tap “Record” in “Music” and play a track in another app. Then “Build film”."),
        Chapter(id:"Timeline",title:"Timeline and cutting",lead:"Clips stand one after another, without gaps. The vertical line, called the playhead, shows the place you see in the preview.",entries:[
            .init("hand.draw","Scrolling","Slide the timeline with your finger. Stretch or squeeze it with two fingers."),
            .init("arrow.left.and.right.square","Whole film","Shows the whole timeline at once. The second tap goes back."),
            .init("scissors","Split","Cuts the clip at the playhead."),
            .init("arrow.right.to.line","Start and end here","Trims the clip exactly at the playhead."),
            .init("arrow.left","Order","Hold a clip and move it. You can also use “Left” and “Right”."),
            .init("plus.square.on.square","Duplicate and Delete","The copy goes right after the clip. A deleted clip comes back when you undo.")
        ],example:"The ride is too long: put the playhead where it gets boring and tap “Split”. Do the same where it gets interesting again. Then delete the piece in the middle."),
        Chapter(id:"Frame and motion",title:"Frame, motion and speed",lead:"Tap a clip and its tools appear in the menu. Slide your finger over the signs to see them all.",entries:[
            .init("crop","Frame","Move the picture with your finger in the preview, and zoom with two fingers. “On person” finds a person by itself. “Slow push-in” brings calm clips to life."),
            .init("arrow.up.left.and.down.right.magnifyingglass","Photo motion","A photo can move closer, farther or to the side. You set the kind of motion and its strength. If the clip is a group of photos from a preset, you can change its kind here, for example “Stack” to “Prints”."),
            .init("gauge.with.needle","Speed","From 0.25× to 4×, constant or variable. “Smooth slow motion” makes the missing frames."),
            .init("wind","Motion blur","“Streak” blurs what moves. It is easiest to see on sped-up clips. “Zoom blur” stretches the edges of the picture, as at high speed."),
            .init("camera.metering.center.weighted","Stabilization","Calms the shake of the camera and zooms the picture in slightly."),
            .init("person.and.background.dotted","Tracking","Mark a person or an object and the frame will follow it. The picture has to be larger than the frame."),
            .init("eraser","Remove object","Draw around the object together with its shadow and tap “Show test”. Zmora tells you whether the result will be good. Small things on a calm background work best. The clip can be at most 2 minutes long.")
        ],example:"A dynamic descent: “Speed”, then “Variable”, 1× at the start, 3× at the end. Slow the next clip down to 0.5×."),
        Chapter(id:"Color",title:"Color",lead:"Choose a ready style or correct the picture yourself. “Color” works on the selected clip, or on the one under the playhead when nothing is selected.",picture:"pomoc-kolor",caption:"You see every style on your own film",entries:[
            .init("camera.filters","Styles","Slide your finger along the list and the film changes right away. Then set the strength of the style."),
            .init("slider.horizontal.3","Light and colors","Exposure makes the picture brighter or darker. There are also contrast, highlights, shadows, temperature, tint and saturation."),
            .init("square.on.square","For the whole film","Copies the style and color settings to all clips."),
            .init("circle.lefthalf.filled","LOG footage","For gray recordings from an iPhone or a drone. Choose your profile and the colors come back.")
        ],example:"Clips from different days: even out the exposure and temperature first, and only then give the whole film one style."),
        Chapter(id:"Effects",title:"Effects",lead:"Tap a clip and choose “Effects”. A tap adds the effect at once and the film shows it in motion. “Turn off” removes it. One clip can have up to six.",picture:"pomoc-efekty",caption:"Rain added to a clip",entries:[
            .init("cloud.snow","Weather","Snow, rain, fog, lightning and light rays."),
            .init("waveform.path","Motion","Camera shake, quick push-in and punch."),
            .init("bolt","Accents","Flash, glitch, strobe, negative and motion echo."),
            .init("film","Style","Old film, comic, pixels, kaleidoscope and mirror. Point cloud turns the picture into glowing specks on black, and looks best with a clear object against the sky. Colour ASCII draws the picture with letters, and the strength changes their size. X-ray shows the picture as a cold, glowing plate, and X-ray person only the human. If the phone finds no person, the picture stays as it was. “Flicker” turns the X-ray on and off up to three times a second, and “Flicker strength” says how much it fades."),
            .init("hand.tap","Here and To the beat","Some effects can be placed at a chosen moment: “Here” means at the playhead, “To the beat” means on the beats of the music."),
            .init("timeline.selection","Effects on the timeline","Every effect has its own purple bar under the clips. Tap it to set or delete the effect. Drag its edge to make it last shorter, longer or across several clips. Hold and drag to make it start somewhere else."),
            .init("sparkles","Many effects","More than three effects fold into one bar called “Effects”. Tap it to unfold or fold them."),
            .init("square.on.square","For the whole film","Gives the same effect to all clips.")
        ],example:"A strong start of the chorus: put the playhead on the beat, turn on “Flash” and tap “Here”."),
        Chapter(id:"Sound",title:"Sound, music and rhythm",lead:"Tap a clip or a track on the timeline to change its sound.",picture:"pomoc-muzyka",caption:"Music settings",entries:[
            .init("speaker.wave.2","Sound of the clip","Volume, fade in, fade out and mute."),
            .init("wind","Remove wind","Quiets the noise of wind in the microphone. Speech stays."),
            .init("music.note","Start at","You choose the second the track starts from."),
            .init("music.note.list","My tracks","Every recording from another app also goes here and is available in all projects. Save music from a film or a file with the star next to the track. “Save all” puts the whole library into a folder, also in iCloud Drive, and “Load” adds it back, for example on a new phone. When Zmora finds the rhythm, it adds the tempo (BPM) to the name. Three dots: rename, share and delete."),
            .init("speaker.wave.2","Sounds","Real recordings: whooshes, hits, bike and drone. “Music”, then “Sounds”. The strongest moment of a whoosh lands on the playhead, so put it on a cut. You can also write to AI: “add whooshes on the transitions”."),
            .init("waveform.badge.magnifyingglass","Cut into sounds","Makes separate pieces from one recording with many sounds. Tap a sound on the timeline or the three dots next to a track. Zmora finds the sounds between silences by itself, and “Sensitivity” changes how many there are. Use the wave like a timeline: slide it under the playhead and tap “Split”, “Start” or “End”. “Save” puts the pieces into “My sounds”, and “Cut on timeline” leaves them in the film in their places."),
            .init("star","My sounds","“Music”, “Sounds”, “Mine”. They are available in every project. Save a single piece from the timeline with “Save sound”. “Save all” in “My tracks” takes these sounds too."),
            .init("waveform.path.badge.plus","Detach sound","The sound of the clip gets its own strip on the timeline, and the clip goes silent. You can cut it, move it and save it. Until you move it under another clip, it disappears together with its own clip."),
            .init("waveform","Duck under speech","The music gets quieter when someone speaks, and comes back by itself."),
            .init("bell.slash","Editing only","You hear the music in Zmora, but not in the finished film. You add the same track later in Instagram. If you want it in the film, turn on “Music from the timeline” in the export."),
            .init("scissors","Trim and move music","Tap the track on the timeline and drag its edge, or use “Split”, “Start here” and “End here”. To move it, hold and drag."),
            .init("record.circle","Record from another app","Tap the note and choose “Record”. Start recording, play the track, for example in Instagram, come back and tap “Finish”. Zmora takes only the sound, without the picture or the microphone, for 10 minutes at most. In the export you decide whether the music goes into the film. Some apps block the sound."),
            .init("metronome","Cuts to the beat","In “More”. Zmora finds the beats and matches the ends of clips to them. You can also tap the rhythm with your finger. Tapped beats show on the timeline as gold lines, and AI sees them too.")
        ],example:"The music is only in Instagram: record it from that app, match the cuts, export the film and add the same track in Instagram, from the same place."),
        Chapter(id:"Titles",title:"Titles, transitions and split screen",lead:"Titles and bars appear on the timeline under the clips. Move and shorten them with your finger.",picture:"pomoc-napis",caption:"Title settings",entries:[
            .init("textformat","Title","It appears at the playhead. Tap it on the film and write right in it. On the dial you change the font, color, look, size and time."),
            .init("sparkles","Title animation","Slide in from below or from the side, pop, stamp, typing letter by letter or word by word. You can also ask AI."),
            .init("textformat.size.larger","The “Block” look","Thick lines of the same width. The words fade in, and over a person only the outline of the letters stays. “Person” changes this to a normal title or a title behind the person."),
            .init("waveform.and.person.filled","Subtitles from speech","“More”, “Titles”, “Subtitles from speech”. The phone listens to the film and places the subtitles at the moment the words are spoken. It listens in the language of the app and skips music. If the iPhone cannot recognize this language by itself, it sends the sound to Apple."),
            .init("mic","Dictate subtitles","The film starts and you speak. The words go to the timeline at that very moment. Tap “Done” to finish. Without headphones the film then plays without sound. Dictating again replaces the dictated subtitles in that place."),
            .init("list.bullet","List of titles","Correct the text, tap the key words to give them a second color, and shift all the speech earlier or later."),
            .init("hand.draw","Place of the title","Move the title with your finger in the preview. Near the middle it snaps into place."),
            .init("captions.bubble","Subtitles from an SRT file","In the same place as “Subtitles from speech”. Loads the whole file at once."),
            .init("rectangle.compress.vertical","Cinema bars","In “More”. Black bars slide in from the top and the bottom."),
            .init("square.on.square.dashed","Transition","Eight ways into a clip: dissolve, black, white, whip, zoom, spin, glitch and light burn. The length of the film does not change."),
            .init("rectangle.split.1x2","Split screen","Two or three films at once, in rows or columns. Choose them from the timeline or from Photos. If a film is already on the timeline, Zmora asks whether to remove it from there. Between the fields there can be white or black lines, and a slider sets their thickness."),
            .init("list.number","Split fields on the timeline","Every field has its own strip under the clip. Tap it to change the film or where it starts.")
        ],example:"Before and after a renovation: tap a clip, choose “Split screen” and 2 columns. Put the old film in the first field and the new one in the second."),
        Chapter(id:"AI",title:"AI assistant",lead:"You write what should change, and AI prepares a proposal. The film does not change until you tap “Apply”. Zmora works just as well without AI.",picture:"pomoc-ai",caption:"The proposal waits, and you see the film above it",entries:[
            .init("sparkles","Where AI is","In every menu under the “AI” sign. The chat lies over the editor, so you see the film all the time. You can hide it while AI is working. A yellow dot means that something is waiting for you."),
            .init("mic","Speak instead of typing","Tap the microphone next to the field and say what to change. The text appears right away, and you send it with the arrow. The keyboard does not open. Speak in the language of the app. The iPhone recognizes the speech, and when it cannot do it alone, Apple does over the internet."),
            .init("waveform.badge.magnifyingglass","Sounds with AI","Write or say: “pick out the sounds from this clip and save each one separately”. AI finds them, saves them in “My sounds” and, if you ask, cuts the sound on the timeline. Write “recognize my sounds and rename them”, and the phone checks what they resemble and AI names them. It is sometimes wrong, especially with short sounds. “Bring back the previous names” undoes the last change."),
            .init("scope","Select and write","Select a clip, a title or music and write, for example, “shorten this”. AI knows what you mean."),
            .init("arrow.up.left.and.arrow.down.right","Small and large","Drag the handle up to see the whole chat, and down to make it smaller or hide it."),
            .init("rectangle.bottomhalf.inset.filled","Panels over the timeline","Split screen, tracking, object removal and rhythm lie over the timeline, just like the chat with AI. Drag them down to hide them."),
            .init("circle.lefthalf.filled","Transparency","The slider uncovers the editor under the chat. The background behind the letters adjusts itself, so that you can read them."),
            .init("key","API key","The assistant needs a key from Anthropic or OpenAI. You pay that company for the questions. A Claude or ChatGPT subscription does not work here. The key stays on the phone."),
            .init("play.rectangle","Before and after","Watch both versions in the main preview before you decide. Undo an applied proposal with the arrow."),
            .init("clock.arrow.circlepath","Coming back to a project","Ask: “Where did we leave off?”. AI knows the latest changes accepted from its proposals and the “What is next” note. It suggests the note by itself, or you write it in the assistant settings. It does not remember changes made by hand."),
            .init("eye","What AI sees","The layout of the film, the text of titles, the history of AI changes, the “What is next” note and measurements such as brightness and rhythm. If you ask for subtitles from speech, also the transcript of what you say in the film. It sees frames of the film only if you allow it.")
        ],example:"“Make this 20 seconds for Instagram, keep the best parts and match the cuts to the music”."),
        Chapter(id:"Export",title:"Export",lead:"Zmora takes the original films in full quality and saves the finished film in Photos.",picture:"pomoc-eksport",caption:"Choose where the film will go",entries:[
            .init("camera","Instagram","The best settings for a reel or a post."),
            .init("film","Film 1080p and 4K","1080p for phones and YouTube. 4K has the best quality and the largest file."),
            .init("gauge.with.dots.needle.67percent","Quality","Standard is enough for every day. A higher one helps when the picture is fast or full of detail, but the file grows. For Instagram Zmora chooses it by itself."),
            .init("speaker.wave.3","Even loudness","The film will be as loud as other films on the internet."),
            .init("iphone","Stay in Zmora","The export works only while the app is open. Do not lock the phone until it ends.")
        ],example:"A reel for Instagram: a project in 9:16, “Frame” and “On person” for clips with people, then Export and “Instagram”."),
        Chapter(id:"Projects",title:"Projects and Mac",lead:"The three dots next to a project show what you can do with it.",entries:[
            .init("ellipsis","Project options","Rename, copy, move to the Mac and delete. You can bring a deleted project back only for a moment, with “Undo”."),
            .init("laptopcomputer.and.arrow.down","Move to Mac","Zmora makes one file with the project and its films. Send it by AirDrop, double-click it on the Mac and open the .lumora file from the new folder in Zmora."),
            .init("square.and.arrow.down","From Mac","On the Mac choose “Pack with films…”, send the whole folder to the phone and select it here."),
            .init("internaldrive","Space on the phone","A project has its own copies of the films. When you delete the project, they disappear together with the proxies, unless another project needs them."),
            .init("globe","Language","The globe above the list of projects. Zmora follows the language of the phone, or stays in the one you choose. AI answers in the same language.")
        ]),
        Chapter(id:"Problems",title:"When something does not work",lead:"The most common situations and what to do then.",entries:[
            .init("hourglass","Text with a percentage over the film","Zmora is preparing something, for example smooth slow motion. You can keep editing in the meantime."),
            .init("hare","The preview stutters","With heavy 4K films Zmora makes proxies in the background, that is light copies for the preview only. The export always takes the originals. To turn them off or delete the copies: “More”, then “Proxy”."),
            .init("tortoise","Slow motion is jerky","Turn on “Smooth slow motion” in “Speed”."),
            .init("icloud.and.arrow.down","A film takes long to add","It is probably being downloaded from iCloud. Connect to Wi-Fi."),
            .init("music.note.list","No music from Instagram","It cannot be downloaded. Edit to your own track or tap the rhythm, and add the music in Instagram."),
            .init("sparkles","AI does not answer","Check the internet, and the credit and limit on the account with the API key.")
        ])
    ]
}
