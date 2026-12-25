//! The tabs, groups and rows of the menu, and their words: VODKA's (`larp-hle/src/settings/menu/catalog.rs`, GPL-3.0-or-later), with this program's
//! keys. What a row does and which values it has is the option's own affair ([`super::options`]).
use std::borrow::Cow;

use darner_input::mnk;

use super::controls::Id;
use super::options::Opt;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Tab {
    Graphics,
    Display,
    Audio,
    Controls,
    KeyBindings,
    Controller,
    DualSense,
    Advanced,
    Dlss5,
}

impl Tab {
    pub(super) const ALL: [Tab; 9] = [
        Self::Graphics, Self::Display, Self::Audio, Self::Controls, Self::KeyBindings, Self::Controller, Self::DualSense, Self::Advanced, Self::Dlss5,
    ];

    pub(super) fn name(self) -> &'static str {
        match self {
            Self::Graphics => "Graphics",
            Self::Display => "Display",
            Self::Audio => "Audio",
            Self::Controls => "Controls",
            Self::KeyBindings => "Key bindings",
            Self::Controller => "Controller",
            Self::DualSense => "DualSense",
            Self::Advanced => "Advanced",
            Self::Dlss5 => "DLSS 5 MOD",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Item {
    Option(&'static str),
    Control(Id),
    /// What an extra button of a pad does, by its place in [`EXTRA_BUTTONS`].
    Pad(usize),
}

pub(super) struct Group {
    pub(super) title: &'static str,
    pub(super) note: Option<&'static str>,
    pub(super) major: bool,
    pub(super) items: &'static [Item],
}

const fn group(title: &'static str, items: &'static [Item]) -> Group {
    Group { title, items, note: None, major: false }
}

/// What the DualSense tab says at its top while no PlayStation controller is in use.
pub(super) const FOR_PLAYSTATION: &str = "For PlayStation controllers.";

pub(super) fn groups(tab: Tab) -> &'static [Group] {
    match tab {
        Tab::Graphics => &[IMAGE, SMOOTHNESS, DETAIL, EFFECTS],
        Tab::Display => &[SCREEN, BRIGHTNESS, CAMERA, OVERLAYS],
        Tab::Audio => &[GAME_SOUND, PAD_SPEAKER],
        Tab::Controls => CONTROLS,
        Tab::KeyBindings => BINDINGS,
        Tab::Controller => BUTTONS,
        Tab::DualSense => &[PAD, PAD_VIBRATION, PAD_LIGHT],
        Tab::Advanced => &[RENDERING, OVERRIDES, SHADOWS, LIGHTING, WATER, TEXTURES, WORLD, MORE],
        Tab::Dlss5 => &[NEURAL, NEURAL_LOOK, NEURAL_PEOPLE, NEURAL_WORLD, NEURAL_SURFACES],
    }
}

const OVERRIDES: Group = Group {
    title: "Engine overrides",
    note: Some("Console settings that were never tested on PC. Some do nothing, and some can break the picture."),
    major: true,
    items: &[],
};

const CONTROLS: &[Group] = &[
    group("Mouse", &[Item::Control(Id::AimSensitivity), Item::Control(Id::StickSensitivity), Item::Control(Id::InvertY), Item::Control(Id::WheelWeaponSwitch)]),
    group("Keyboard", &[Item::Control(Id::SprintMode), Item::Control(Id::NativeActions), Item::Control(Id::AutoPadLayout), Item::Control(Id::PromptStyle)]),
    group("Driving", &[Item::Control(Id::KeyboardDriving), Item::Control(Id::VehicleAutoCenter)]),
];

// (Names are resolved as this is compiled, so that another order there cannot move a key to another group.)
const fn bind(key: &str) -> Item {
    let mut i = 0;
    while i < mnk::CONTROLS.len() {
        let candidate = mnk::CONTROLS[i].key.as_bytes();
        if candidate.len() == key.len() {
            let mut j = 0;
            while j < key.len() && candidate[j] == key.as_bytes()[j] {
                j += 1;
            }
            if j == key.len() {
                return Item::Control(Id::Bind(i));
            }
        }
        i += 1;
    }
    panic!("unknown binding")
}

const BINDINGS: &[Group] = &[
    group("On foot", &[
        bind("MoveUp"), bind("MoveDown"), bind("MoveLeft"), bind("MoveRight"), bind("A"), bind("X"), bind("LS"), bind("RS"), bind("Dive"), bind("Sprint"),
        bind("Walk"),
    ]),
    group("Combat", &[bind("RT"), bind("LT"), bind("B"), bind("LB"), bind("RB"), bind("QuickThrow"), bind("SwitchShoulder"), bind("Focus")]),
    group("Vehicles", &[bind("Y"), bind("Handbrake"), bind("Horn"), bind("Headlights"), bind("VehicleAim")]),
    group("Aircraft", &[bind("AircraftYawLeft"), bind("AircraftYawRight"), bind("AircraftPitchForward"), bind("AircraftPitchBack"), bind("AircraftGear")]),
    group("Phone and menus", &[bind("DpadRight"), bind("DpadUp"), bind("View"), bind("Menu"), bind("DpadDown"), bind("DpadLeft")]),
    group("Minigames", &[bind("RightStickMouse"), bind("LookUp"), bind("LookDown"), bind("LookLeft"), bind("LookRight")]),
    group("Defaults", &[Item::Control(Id::ResetDefaults)]),
];

/// The buttons a game's pad does not have, by their place in [`darner_input::pad_bindings::BUTTONS`], and what they are called here.
pub(super) const EXTRA_BUTTONS: [(usize, &str, &str); 5] = [
    (21, "Left paddle", "What the left paddle on the back does."),
    (20, "Right paddle", "What the right paddle on the back does."),
    (23, "Left Fn button", "What the left Fn button (Elite: the lower left paddle) does."),
    (22, "Right Fn button", "What the right Fn button (Elite: the lower right paddle) does."),
    (19, "Mute button", "What the DualSense's mute button (Xbox: Share) does."),
];

const BUTTONS: &[Group] = &[group("DualSense Edge and Elite", &[Item::Pad(0), Item::Pad(1), Item::Pad(2), Item::Pad(3), Item::Pad(4)])];

#[derive(Clone, Copy, Debug)]
pub(super) struct Words {
    pub(super) label: &'static str,
    pub(super) about: &'static str,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum Kind {
    Stepper,
    Switch,
    Slider,
    Fixed,
}

struct Entry {
    words: Words,
    kind: Kind,
    visible: fn(&dyn Fn(&str) -> f64) -> bool,
    descending: bool,
}

const fn row(label: &'static str, about: &'static str) -> Entry {
    Entry { words: Words { label, about }, kind: Kind::Stepper, visible: |_| true, descending: false }
}

impl Entry {
    const fn when(mut self, visible: fn(&dyn Fn(&str) -> f64) -> bool) -> Self {
        self.visible = visible;
        self
    }

    const fn slider(mut self) -> Self {
        self.kind = Kind::Slider;
        self
    }

    const fn reverse(mut self) -> Self {
        self.descending = true;
        self
    }
}

// Each key stands in one place, both for its group and for being found.
macro_rules! options {
    ($($group:ident($title:literal) { $($key:literal => $row:expr,)+ })+) => {
        $(const $group: Group = group($title, &[$(Item::Option($key)),+]);)+

        fn entry(key: &str) -> Option<Entry> {
            match key {
                $($($key => Some(const { $row }),)+)+
                _ => None,
            }
        }
    };
}

options! {
    IMAGE("Image quality") {
        "upscaler" => row("Upscaling",
            "Rebuilds a sharp image from fewer pixels. TAAU is the game's own upscaler. DLSS needs an RTX GPU."),
        "upscaler_mode" => row("Upscaling mode",
            "Lower modes render fewer pixels for more FPS. Native renders at full resolution.")
            .when(|v| v("upscaler") > 0.0),
        "upscaler_sharpening" => row("Sharpness",
            "Raise it for crisper detail. Too high adds bright halos around edges.")
            .slider().when(|v| v("upscaler") > 0.0),
        "upscaler_sharpener" => row("Sharpening filter",
            "Which filter makes the picture crisper: RCAS, or CAS with DLSS.")
            .when(|v| v("upscaler") > 0.0 && v("upscaler_sharpening") > 0.0),
        "ray_reconstruction" => row("Ray Reconstruction",
            "Uses DLSS to clean up noise in ray-traced reflections and shadows. Uses more VRAM."),
        "rr_raw" => row("Raw reflections",
            "Sharper, fuller reflections, especially on water. Costs some FPS. Needs DLSS with Ray Reconstruction.")
            .when(|v| v("upscaler") == 1.0 && v("ray_reconstruction") > 0.0),
    }
    SMOOTHNESS("Smoothness and response") {
        "frame_generation" => row("Frame generation",
            "Adds frames for smoother motion. Needs DLSS upscaling. It adds input delay, so turn it on when the game already runs at 40 FPS or more."),
        "frame_generator" => row("Frame generation type",
            "What makes the frames in between. DLSS works on RTX 40 and 50 and makes the most of them.")
            .when(|v| v("frame_generation") > 0.0),
        "reflex" => row("NVIDIA Reflex",
            "Makes the game react faster to your input. Boost also keeps the GPU clock high, which uses more power."),
        "frame_warp" => row("Reflex Frame Warp",
            "Shifts each frame to your latest aim. Needs an RTX GPU and an upscaler. Works with frame generation on or off."),
        "pace" => row("Smooth frame pacing",
            "Keeps frames evenly spaced when the game runs below the frame rate limit. May add a little input delay."),
    }
    DETAIL("Detail") {
        "texture_detail" => row("Texture quality",
            "Lower this first if you run out of VRAM. Each step down halves the resolution of streamed textures.")
            .reverse(),
        "mip_bias" => row("Texture sharpness",
            "Keeps fine texture detail when upscaling. Choose Off if metal grating or fabric shimmers."),
        "aniso" => row("Anisotropic filtering",
            "Keeps roads, floors and walls sharp when seen at a low angle."),
        "draw_distance" => row("Draw distance",
            "How far away objects and grass keep their detail. Below 100%, the game also hides more small objects.")
            .slider(),
        "crowd_density" => row("Pedestrian density", "Fewer pedestrians take load off the CPU in busy areas.").slider(),
        "traffic_density" => row("Traffic density",
            "Fewer moving and parked vehicles take load off the CPU in busy areas.").slider(),
    }
    EFFECTS("Effects") {
        "motion_blur" => row("Motion blur", "Blurs fast movement."),
        "depth_of_field" => row("Depth of field", "Blurs whatever is outside the camera's focus, mostly in cutscenes."),
        "vignette" => row("Vignette", "Darkens the corners of the screen."),
        "aim_vignette" => row("Aim and speed vignette", "Darkens the corners while you aim or drive fast."),
        "dark_edges" => row("Dark screen edges",
            "Darkens the borders of the picture. If the edges look blocky with this off, turn it back on."),
        "heat_haze" => row("Heat haze", "Shimmer above hot roads and engines."),
    }
    NEURAL("DLSS 5") {
        "neural_rendering" => row("DLSS 5 (Neural Rendering)",
            "DLSS 5 lighting for RTX GPUs. Turn it on to choose how strongly it touches skin, cars, lights and more. Needs an \
             upscaler. Uses a lot of GPU power and VRAM."),
        "neural_rendering_scale" => row("Neural Rendering resolution",
            "Lower values reduce GPU work and soften fine detail. Your display resolution stays the same.")
            .slider().when(|v| v("neural_rendering") > 0.0),
        "neural_rendering_style" => row("Neural Rendering style",
            "Natural keeps the game's exposure and colours. Standard and cinematic add stronger contrast and shadow darkening.")
            .when(|v| v("neural_rendering") > 0.0),
        "neural_rendering_preset" => row("Neural Rendering preset",
            "Model variant: Auto lets the driver choose, A is the main model, and B is the lighter, faster model.")
            .when(|v| v("neural_rendering") > 0.0),
        "neural_rendering_strength" => row("Neural Rendering strength",
            "Blends the neural picture with the game's own picture in linear light. Lower values keep more of the original lighting.")
            .slider().when(|v| v("neural_rendering") > 0.0),
        "neural_rendering_auto_mask" => row("Neural Rendering auto mask",
            "Lets DLSS 5 automatically mask characters and foreground elements (default on). Updates live.")
            .when(|v| v("neural_rendering") > 0.0),
        "neural_rendering_show" => row("Show what counts as what",
            "Skin red, clothes blue, hair purple, eyes white, paint orange, cars yellow, plants green, ground brown, lights cyan, in cars dark green.")
            .when(|v| v("neural_rendering") > 0.0),
    }
    NEURAL_LOOK("What it changes") {
        "neural_rendering_detail" => row("Neural Rendering detail",
            "Fine surface detail and micro-contrast added by DLSS 5. Lower values reduce sharpening without lowering resolution.")
            .slider().when(|v| v("neural_rendering") > 0.0),
        "neural_rendering_shadows" => row("DLSS 5 shadows",
            "How much DLSS 5 may darken: the shadows and shade it adds. 0% keeps only what it makes lighter.")
            .slider().when(|v| v("neural_rendering") > 0.0),
        "neural_rendering_highlights" => row("DLSS 5 light and shine",
            "How much DLSS 5 may lighten: the light, glow and reflections it adds. 0% keeps only what it makes darker.")
            .slider().when(|v| v("neural_rendering") > 0.0),
        "neural_rendering_color" => row("DLSS 5 color",
            "How much DLSS 5 may shift colors. 0% changes only how light or dark things are.")
            .slider().when(|v| v("neural_rendering") > 0.0),
        "neural_rendering_local_tone" => row("Neural Rendering local tone",
            "Local contrast and tone mapping strength applied by DLSS 5 (default 0%). Updates live without recreating the model.")
            .slider().when(|v| v("neural_rendering") > 0.0),
        "neural_rendering_skin_detail" => row("Neural Rendering skin detail",
            "Detail strength on character skin: Auto follows the model default, or set 0% to 100% live without recreating the model.")
            .when(|v| v("neural_rendering") > 0.0),
    }
    NEURAL_PEOPLE("People") {
        "neural_rendering_skin" => row("Skin",
            "How much of DLSS 5 skin takes. 0% leaves it as the game draws it. Telling skin from clothes needs Ray Reconstruction on.")
            .slider().when(|v| v("neural_rendering") > 0.0),
        "neural_rendering_clothes" => row("Clothes",
            "How much of DLSS 5 clothes, shoes and what people wear take. Needs Ray Reconstruction on.")
            .slider().when(|v| v("neural_rendering") > 0.0),
        "neural_rendering_hair" => row("Hair",
            "How much of DLSS 5 hair and beards take. Needs Ray Reconstruction on.")
            .slider().when(|v| v("neural_rendering") > 0.0),
        "neural_rendering_eyes" => row("Eyes",
            "How much of DLSS 5 eyes take. Needs Ray Reconstruction on.")
            .slider().when(|v| v("neural_rendering") > 0.0),
        "neural_rendering_people_in_cars" => row("People inside cars",
            "How much of DLSS 5 people seen inside a car take, as a share of what the car takes.")
            .slider().when(|v| v("neural_rendering") > 0.0),
    }
    NEURAL_WORLD("Cars and world") {
        "neural_rendering_car_paint" => row("Car paint",
            "How much of DLSS 5 the paint of cars takes. Needs Ray Reconstruction on.")
            .slider().when(|v| v("neural_rendering") > 0.0),
        "neural_rendering_cars" => row("Glass, wheels, rest of cars",
            "How much of DLSS 5 the rest of a car takes: glass, wheels, trim and inside.")
            .slider().when(|v| v("neural_rendering") > 0.0),
        "neural_rendering_plants" => row("Trees and plants",
            "How much of DLSS 5 trees, bushes and grass take.")
            .slider().when(|v| v("neural_rendering") > 0.0),
        "neural_rendering_ground" => row("Roads and ground",
            "How much of DLSS 5 roads, sidewalks, floors and sand take. Needs Ray Reconstruction on.")
            .slider().when(|v| v("neural_rendering") > 0.0),
        "neural_rendering_buildings" => row("Buildings and objects",
            "How much of DLSS 5 everything else takes: buildings, walls, street furniture, props.")
            .slider().when(|v| v("neural_rendering") > 0.0),
        "neural_rendering_lights" => row("Lights and glowing signs",
            "How much of DLSS 5 lamps, neon, screens and glowing signs take. Needs Ray Reconstruction on.")
            .slider().when(|v| v("neural_rendering") > 0.0),
        "neural_rendering_sky" => row("Sky",
            "How much of DLSS 5 the sky takes.")
            .slider().when(|v| v("neural_rendering") > 0.0),
    }
    NEURAL_SURFACES("Surfaces and places") {
        "neural_rendering_metal" => row("Metal",
            "Comes on top of the strengths above, on everything but people. 100% changes nothing. Needs Ray Reconstruction on.")
            .slider().when(|v| v("neural_rendering") > 0.0),
        "neural_rendering_shiny" => row("Shiny and wet surfaces",
            "Glass, polish, puddles. Comes on top of the strengths above, on everything but people. Needs Ray Reconstruction on.")
            .slider().when(|v| v("neural_rendering") > 0.0),
        "neural_rendering_rough" => row("Rough surfaces",
            "Concrete, asphalt, bark. Comes on top of the strengths above, on everything but people. Needs Ray Reconstruction on.")
            .slider().when(|v| v("neural_rendering") > 0.0),
        "neural_rendering_in_shadow" => row("Places in shadow",
            "Comes on top of the strengths above wherever little light falls. 100% changes nothing.")
            .slider().when(|v| v("neural_rendering") > 0.0),
        "neural_rendering_in_light" => row("Places in bright light",
            "Comes on top of the strengths above wherever bright light falls. 100% changes nothing.")
            .slider().when(|v| v("neural_rendering") > 0.0),
        "neural_rendering_near" => row("Close by (under 10 m)",
            "Comes on top of the strengths above for what is near the camera. 100% changes nothing.")
            .slider().when(|v| v("neural_rendering") > 0.0),
        "neural_rendering_far" => row("Far away (over 100 m)",
            "Comes on top of the strengths above for what is far from the camera. 100% changes nothing.")
            .slider().when(|v| v("neural_rendering") > 0.0),
        "neural_rendering_motion" => row("Calm fast movement",
            "Keeps the road clean at speed: what moves fast takes the light of DLSS 5 but not its detail. 0% turns that off.")
            .slider().when(|v| v("neural_rendering") > 0.0),
    }
    GAME_SOUND("Game sound") {
        "game_output" => row("Play the game on",
            "Moves the game's sound at once and sets its general volume to the one below. \
             On Redragon the controller's sounds are only on the controller."),
        "headphones_volume" => row("Headphones volume",
            "The game's general volume when you play on headphones. \
             The game's own slider still works until you switch again.").slider(),
        "speakers_volume" => row("Redragon volume",
            "The game's general volume when you play on the speakers. \
             The game's own slider still works until you switch again.").slider(),
    }
    SCREEN("Screen") {
        "display_mode" => row("Display mode", "Alt+Enter switches between them while you play."),
        "resolution" => row("Resolution",
            "The game sets this once when it starts. It is kept in settings.ini."),
        "frame_rate" => row("Frame rate limit",
            "A steady lower limit can feel smoother than a higher frame rate that jumps around."),
    }
    BRIGHTNESS("Brightness and HDR") {
        "gamma" => row("Gamma", "Higher values look darker.").slider().when(|v| v("hdr") == 0.0),
        "hdr" => row("HDR", "Turn on HDR in the Windows display settings first."),
        "hdr_max_nits" => row("Peak brightness",
            "Set this to your display's maximum brightness. Too high can turn highlights plain white.")
            .when(|v| v("hdr") > 0.0),
        "hdr_paper_white" => row("HUD brightness", "Brightness of the HUD, the menus and these overlays.")
            .when(|v| v("hdr") > 0.0),
    }
    CAMERA("Camera") {
        "first_person" => row("First-person view",
            "Shows your character's view on foot and in vehicles. F7 switches it while you play."),
        "first_person_fov" => row("First-person field of view",
            "How wide the view is, measured horizontally at 16:9. Zoom still works.")
            .slider().when(|v| v("first_person") > 0.0),
    }
    OVERLAYS("Overlays") {
        "perf_overlay" => row("Performance overlay",
            "Show a compact frame rate display or detailed performance statistics."),
        "panel_scale" => row("Performance overlay size",
            "Size of the performance overlay. Large sizes shrink to fit your screen.").slider(),
        "panel_corner" => row("Performance overlay position",
            "Choose which corner of the screen shows the performance overlay."),
        "panel_opacity" => row("Overlay opacity",
            "Lower values show more of the game behind the performance overlay, settings and notices. Text stays solid."),
    }
    RENDERING("Rendering") {
        "scaling_mode" => row("Render scale", "Render resolution when upscaling is TAAU.")
            .slider().when(|v| v("upscaler") == 0.0),
        "taa" => row("Temporal anti-aliasing",
            "Smooths jagged edges by blending several frames. Set to 0 to turn it off."),
        "motion_blur_limit" => row("Motion blur limit", "The longest streak the blur can make.")
            .when(|v| v("motion_blur") > 0.0),
        "motion_blur_scale" => row("Motion blur strength", "How strong the blur is.")
            .when(|v| v("motion_blur") > 0.0),
        "frame_warp_reach" => row("Frame Warp reach",
            "The most Frame Warp can turn the view in one frame. Above 1.9° the screen edges can blur.")
            .when(|v| v("frame_warp") > 0.0),
        "sync_interval" => row("Sync interval",
            "How many display refreshes each frame lasts. Only sets the frame rate when the game's limit is zero."),
    }
    SHADOWS("Shadows and ray tracing") {
        "directional_shadow_quality" => row("Sun shadows", "Quality of the sun's shadows."),
        "local_shadow_quality" => row("Local light shadows", "Quality of shadows cast by nearby lights."),
        "rt_directional_shadows" => row("Ray-traced sun shadows", "Quality of ray-traced shadows cast by the sun."),
        "rt_local_shadows" => row("Ray-traced local shadows", "Quality of ray-traced shadows cast by nearby lights."),
        "rt_lod_light_shadows" => row("Ray-traced distant lights",
            "Uses ray tracing for shadows cast by distant lights."),
        "rt_dynamic_shadows" => row("Ray-traced moving shadows", "Uses ray tracing for shadows of moving objects."),
        "bvh_quality" => row("Ray-tracing detail",
            "Quality of the structures the game uses to trace rays through the scene."),
        "directional_screen_space_shadow_quality" => row("On-screen sun shadows",
            "Quality of sun shadows calculated from what is visible on screen."),
        "world_height_shadow_quality" => row("Terrain shadows",
            "Quality of shadows calculated from the height of the terrain."),
        "shadow_alpha_shadow_quality" => row("See-through shadows", "Quality of shadows cast by see-through surfaces."),
        "shadow_alpha_tinted_shadows" => row("Tinted shadows", "Lets see-through surfaces tint their shadows."),
        "shadow_grass_shadows" => row("Grass shadows", "Quality of shadows cast by grass."),
        "shadow_long_shadows" => row("Long shadows", "Lets objects cast long shadows."),
        "shadow_particle_shadows" => row("Particle shadows", "Lets particles cast shadows."),
        "shadow_soft_shadows" => row("Soft shadows", "Quality of the soft edges of shadows."),
    }
    LIGHTING("Lighting and fog") {
        "global_illumination_quality" => row("Global illumination", "Quality of light that bounces off surfaces."),
        "volumetrics_quality" => row("Fog and light shafts", "Quality of effects such as fog and shafts of light."),
        "lighting_quality" => row("Lighting", "Quality of the lighting in the scene."),
        "volumetrics_lighting_quality" => row("Fog lighting",
            "Quality of the lighting in fog and other effects in the air."),
        "volumetrics_raymarch_resolution_unclamped" => row("Uncapped fog resolution",
            "Removes the resolution limit when tracing light through fog and similar effects."),
        "alpha_transmission" => row("Light through thin surfaces",
            "Quality of light passing through leaves, cloth and other thin surfaces."),
        "subsurface_scatter_quality" => row("Light under the skin",
            "Quality of light scattered just below surfaces such as skin."),
        "lens_flares_screen_res_div_exponent" => row("Lens flare resolution",
            "Resolution of lens flares as a fraction of the screen size.").reverse(),
        "timecycle_quality" => row("Time of day",
            "Quality of lighting and other effects that change with the time of day."),
    }
    WATER("Water and reflections") {
        "water_quality" => row("Water", "Quality of the water in the scene."),
        "reflection_quality" => row("Reflections", "Quality of reflections."),
        "mirror_quality" => row("Mirrors", "Quality of reflections in mirrors."),
        "water_lighting_quality" => row("Water lighting", "Quality of the lighting on water."),
        "water_reflection_res_x" => row("Water reflection width", "Width of the reflection on water, in pixels."),
        "water_reflection_res_y" => row("Water reflection height", "Height of the reflection on water, in pixels."),
        "water_reflection_ssr" => row("On-screen reflections on water",
            "Uses what is visible on screen to draw reflections on water."),
        "water_simulation_quality" => row("Water movement", "Quality of the water simulation."),
        "water_surface_wave_sim_quality" => row("Surface waves", "Quality of waves on the surface of the water."),
        "water_tessellation_quality" => row("Water surface detail",
            "How finely the game divides the water surface into shapes."),
        "ssro_sample_count" => row("Reflection and shading samples",
            "How many samples the game takes from the screen for reflections and shading where light is blocked."),
    }
    TEXTURES("Textures and distance") {
        "grass_lod" => row("Grass distance", "How far away grass keeps its detail.").slider(),
        "object_detail_distance" => row("Object distance", "How far away objects keep their detail.").slider(),
        "texture_distance_all" => row("Texture distance", "How far away textures keep their detail.").slider(),
        "texture_distance_high_mat" => row("High-detail material distance",
            "How far away textures on high-detail materials keep their detail.").slider(),
        "texture_distance_medium_mat" => row("Medium-detail material distance",
            "How far away textures on medium-detail materials keep their detail.").slider(),
        "texture_distance_low_mat" => row("Low-detail material distance",
            "How far away textures on low-detail materials keep their detail.").slider(),
        "texture_distance_buildings" => row("Building texture distance",
            "How far away building textures keep their detail.").slider(),
        "texture_distance_objects" => row("Object texture distance",
            "How far away object textures keep their detail.").slider(),
        "texture_distance_hd_models" => row("Detailed model texture distance",
            "How far away textures on high-detail models keep their detail.").slider(),
        "texture_distance_lone_hd" => row("Standalone model texture distance",
            "How far away textures keep their detail on high-detail models without a parent model.").slider(),
        "texture_distance_distant" => row("Distant model textures",
            "How far away textures on distant models keep their detail.").slider(),
        "texture_distance_far_1" => row("Far model textures, level 1",
            "How far away textures keep their detail on the first level of far models.").slider(),
        "texture_distance_far_2" => row("Far model textures, level 2",
            "How far away textures keep their detail on the second level of far models.").slider(),
        "texture_distance_far_3" => row("Far model textures, level 3",
            "How far away textures keep their detail on the third level of far models.").slider(),
        "texture_distance_far_4" => row("Far model textures, level 4",
            "How far away textures keep their detail on the fourth level of far models.").slider(),
        "texture_quality" => row("Engine texture quality",
            "No part of the game is known to read this texture quality setting."),
        "texture_streaming_quality" => row("Texture streaming",
            "Quality of texture loading as you move through the world."),
        "texture_upgrades_a_frame" => row("Texture upgrades per frame",
            "How many textures can switch to a higher level of detail in one frame."),
        "texture_level_bias" => row("Texture detail bias",
            "Negative values sharpen textures and positive values soften them.").reverse(),
        "decoration_texture_shift" => row("Decoration texture resolution",
            "Resolution of decoration textures as a fraction of their full size.").reverse(),
        "small_cull_threshold" => row("Small object cutoff",
            "Objects smaller than this are hidden, so lower values keep more objects visible.").reverse(),
        "imposter_quality" => row("Distant stand-ins", "Quality of the flat images that stand in for distant objects."),
        "sharpen_intensity" => row("Engine sharpening",
            "No part of the game is known to read this extra sharpening strength.").slider(),
    }
    WORLD("World, vehicles and people") {
        "particle_quality" => row("Particles", "Quality of particles such as smoke, sparks and dust."),
        "tree_quality" => row("Trees", "Quality of the trees in the scene."),
        "vehicle_hd_count" => row("High-detail vehicles",
            "How many vehicles can appear in high detail at once.").slider(),
        "vehicle_lod_bias" => row("Vehicle detail bias", "Adjusts the level of detail the game chooses for vehicles."),
        "vehicle_texture_limit" => row("Vehicle texture limit", "Highest texture quality allowed for vehicles."),
        "damage_models_enabled" => row("Damage models", "Shows damage to vehicles and objects."),
        "people_texture_limit" => row("Character texture limit", "Highest texture quality allowed for people."),
        "people_props_texture_limit" => row("Accessory texture limit",
            "Highest texture quality allowed for people's accessories."),
        "weapon_texture_limit" => row("Weapon texture limit", "Highest texture quality allowed for weapons."),
        "hair_gpu_memory_budget" => row("Hair memory budget", "How much GPU memory the game sets aside for hair."),
        "hair_simulation_quality" => row("Hair movement", "Quality of the hair simulation."),
        "fur_display_quality" => row("Fur", "Quality of the fur the game draws."),
        "tree_tessellation_enabled" => row("Extra tree geometry",
            "Divides tree surfaces into smaller shapes for finer detail."),
        "tessellation" => row("Surface detail", "How finely the game divides surfaces into smaller shapes."),
        "pom_quality" => row("Surface depth", "Quality of the depth effect that makes flat textures look uneven."),
        "decal_quality" => row("Decals", "Quality of markings applied to surfaces."),
        "deepsurface_quality" => row("Snow, mud and sand",
            "Quality of surfaces that change shape, such as snow, mud and sand."),
        "map_msaa" => row("Smooth map edges", "Uses multiple samples per pixel to smooth edges on the map."),
        "vrs_enabled" => row("Variable-rate shading",
            "Lets the GPU shade different parts of the picture at different levels of detail."),
        "async_compute_enabled" => row("Asynchronous compute",
            "Lets the game send calculations to a separate GPU queue."),
        "transfer_queues_enabled" => row("Transfer queues", "Lets the game use separate queues for data transfers."),
        "desired_fps" => row("Desired frame rate",
            "No part of the game is known to read this second frame rate setting."),
        "graphics_quality_preset" => row("Engine graphics preset",
            "No part of the game is known to read this graphics preset number."),
    }
    PAD_SPEAKER("DualSense speaker") {
        "controller_speaker" => row("Controller speaker", "Plays the phone, calls, the GPS and the police radio on the controller."),
        "controller_speaker_volume" => row("Controller volume", "How loud the controller's speaker is.").slider(),
        "controller_speaker_in_game" => row("Also in the game's sound", "How much of what the controller plays is on the main output as well.").slider(),
        "controller_speaker_phone" => row("Phone and GPS", "Whether the phone, calls and the GPS are on the controller."),
        "controller_cop_scanner" => row("Police radio", "Whether the police radio is on the controller."),
        "controller_mute_button" => row("Mute button switches sounds", "The mute button takes the controller's sounds to the main output and back."),
    }
    PAD("Controller") {
        "vibration_strength" => row("Vibration strength", "How strongly the controller shakes."),
        "ds_haptics" => row("Haptic feedback", "The DualSense's fine vibration in place of the ordinary one."),
        "haptics_gain" => row("Haptics boost", "Makes the DualSense's fine vibration stronger."),
        "ds_triggers" => row("Adaptive triggers", "The triggers push back when you aim, shoot, brake and accelerate."),
        "ds_trigger_strength" => row("Trigger strength", "How hard the triggers push back."),
        "ds_trigger_strength_left" => row("Left trigger strength", "The left trigger's own strength."),
        "ds_trigger_strength_right" => row("Right trigger strength", "The right trigger's own strength."),
        "trigger_vibration_strength" => row("Trigger vibration", "How strongly the triggers of an Xbox controller shake."),
    }
    PAD_VIBRATION("What makes it shake") {
        "vibration_game" => row("The game's own", "The vibration the game asks for."),
        "vibration_braking" => row("Braking", "Hard braking."),
        "vibration_traction" => row("Losing grip", "Tires that slip."),
        "vibration_shifts" => row("Gear shifts", "Every change of gear."),
        "vibration_damage" => row("Damage", "Being hit."),
        "vibration_crashes" => row("Crashes", "Hitting something with a vehicle."),
        "vibration_landings" => row("Landings", "Coming down after a jump or a fall."),
    }
    PAD_LIGHT("Light") {
        "ds_lightbar" => row("Light bar", "Dynamic follows the game: police lights, health and who you play."),
    }
    MORE("Only in Polka") {
        "ray_tracing" => row("Ray tracing", "What the ray-traced effects run on."),
        "dlss_preset" => row("DLSS model", "Which of DLSS's models draws the picture when Ray Reconstruction is off."),
        "rr_preset" => row("Ray Reconstruction model", "Which of Ray Reconstruction's models is used."),
        "neural_rendering_ui_correction" => row("DLSS 5 keeps the interface", "Tells DLSS 5 to leave the interface alone."),
        "exposure" => row("Exposure", "Makes the finished picture brighter or darker."),
        "distant_rt_shadows" => row("Distant ray-traced shadows", "Ray-traced shadows of things far away."),
        "shadow_lift" => row("Lighter shadows", "Makes dark shadows a little lighter."),
        "water_light" => row("Light on water", "The light of lamps on water."),
        "mirror_light" => row("Light in mirrors", "The light on what mirrors show."),
        "light_estimate" => row("Light estimate", "How the bounced light is worked out."),
        "reflection_estimate" => row("Reflection estimate", "How reflections are worked out."),
        "neutral_probe" => row("Neutral light probes", "Takes the color cast out of the light in shaded places."),
        "fog_cap" => row("Fog limit", "The most light fog may take on."),
        "leave_out" => row("Effects left out", "Effects that are not drawn."),
        "darkening_strength" => row("Darkening strength", "How strong the dark screen edges and the overlay are."),
        "screen_overlay" => row("Screen overlay", "The dirt and haze over the picture."),
        "lens_flare" => row("Lens flares", "Flares around bright lights."),
        "weather" => row("Weather", "Which weathers come."),
        "hud_placement" => row("Radar place", "Where the radar is on a picture wider than 16:9."),
        "hud_scale" => row("Radar size", "How large the radar is."),
        "aspect_ratio" => row("Picture shape", "Another shape for the picture."),
        "supersampling" => row("Supersampling", "Draws a larger picture than the screen's and makes it smaller."),
        "stretch" => row("Fill the window", "The picture fills the window whatever its shape is."),
        "pause_bars" => row("Black beside menus", "Black beside the menus that stop the game, on a picture wider than they are."),
        "cutscene_bars" => row("Cutscene bars", "The black bars above and below scenes."),
        "skip_intro" => row("Skip intro films", "Leaves out the films before the menu."),
        "skip_start" => row("Skip the start screen", "Answers the start screen for you."),
        "preload_workers" => row("Shader threads", "Threads that prepare shaders before you play."),
        "pause_idle" => row("Rest while paused", "The game runs slowly when it is paused and nobody touches it."),
        "keep_awake" => row("Keep the screen on", "Windows does not turn off the screen while you play."),
        "dark_title" => row("Dark title bar", "The title bar of the window."),
        "screenshot_folder" => row("Screenshots go to", "The folder pictures of the screen are kept in."),
        "record_side" => row("Drawing threads first", "The threads that draw come before other programs'."),
        "nvapi_cvv" => row("Card memory by the driver", "Uses NVIDIA's driver for memory both the processor and the card reach."),
        "hw_rt_host" => row("Ray structures: place", "Where the structures for ray tracing are made."),
        "hw_rt_positions" => row("Ray structures: positions", "How the positions in them are kept."),
        "hw_rt_compact" => row("Ray structures: smaller", "Makes them smaller once they are built."),
        "dsp_gain" => row("Reverb volume", "How loud what the reverbs give is."),
        "adapter" => row("Graphics card", "The card that draws the game."),
    }
}

pub(super) fn words(key: &str) -> Words {
    entry(key).map_or(Words { label: "", about: "" }, |e| e.words)
}

/// "light bar color" as "Light bar color".
fn capital(text: &str) -> String {
    let mut chars = text.chars();
    chars.next().map_or_else(String::new, |c| c.to_uppercase().chain(chars).collect())
}

/// A choice's name as the menu has it.
pub(super) fn choice<'a>(key: &str, text: &'a str) -> Cow<'a, str> {
    Cow::Borrowed(match (key, text) {
        ("game_output", "windows") => "Windows default",
        ("game_output", "headphones") => "Headphones",
        ("game_output", "speakers") => "Redragon",
        ("upscaler", "off") => "TAAU",
        ("upscaler_sharpening", "1") => "1.0",
        ("texture_detail", "1 level down") => "Half",
        ("texture_detail", "2 levels down") => "Quarter",
        ("decoration_texture_shift" | "lens_flares_screen_res_div_exponent", shift) => match shift {
            "0" => "Full",
            "1" => "Half",
            "2" => "Quarter",
            "3" => "1/8",
            "4" => "1/16",
            _ => shift,
        },
        ("controller_speaker", "on") => "Controller only",
        ("controller_speaker", "both") => "Controller and main output",
        ("resolution", _) => return text.replace('x', "×").into(),
        ("hdr_max_nits" | "hdr_paper_white", _) if text.parse::<u32>().is_ok() => return format!("{text} nits").into(),
        ("first_person_fov" | "frame_warp_reach", _) if text.parse::<f32>().is_ok() => return format!("{text}°").into(),
        ("perf_overlay", "0") => "Off",
        ("perf_overlay", "mini") => "Simple",
        ("perf_overlay", "1") => "Full",
        ("mip_bias", "auto") => "Sharp",
        ("mip_bias", "auto-soft") => "Soft",
        (_, "dlss") => "DLSS",
        (_, "fsr") => "FSR",
        (_, "rcas") => "RCAS",
        (_, "cas") => "CAS",
        _ if text.starts_with(|c: char| c.is_ascii_lowercase()) => return capital(text).into(),
        _ => text,
    })
}

pub(super) fn kind(of: &Opt) -> Kind {
    let [a, b] = [0, 1].map(|i| of.choices.get(i).map_or(f64::NAN, |c| c.value));
    match entry(of.key) {
        _ if of.key == "resolution" => Kind::Fixed,
        _ if of.choices.len() == 2 && [a.min(b), a.max(b)] == [0.0, 1.0] && of.is_a_switch() => Kind::Switch,
        Some(e) if of.choices.len() > 2 => e.kind,
        _ => Kind::Stepper,
    }
}

/// The choices in the order the menu goes through them.
pub(super) fn order(of: &Opt) -> Vec<usize> {
    let mut all: Vec<_> = (0..of.choices.len()).collect();
    // (Names and not sizes, or a few words before the numbers.)
    if matches!(of.key, "neural_rendering_style" | "mip_bias" | "hdr_max_nits" | "panel_corner" | "ds_lightbar") || !of.numbers {
        return all;
    }
    all.sort_by(|&a, &b| of.choices[a].value.total_cmp(&of.choices[b].value));
    if entry(of.key).is_some_and(|e| e.descending) {
        all.reverse();
    }
    // (The engine has nought for the full resolution, before all the fractions.)
    if of.key == "scaling_mode" {
        all.rotate_left(1);
    }
    all
}

pub(super) fn relevant(key: &str, value: &dyn Fn(&str) -> f64) -> bool {
    entry(key).is_none_or(|e| (e.visible)(value))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn all() -> Vec<Item> {
        Tab::ALL.iter().flat_map(|&tab| groups(tab)).flat_map(|g| g.items).copied().collect()
    }

    #[test]
    fn every_row_stands_once_and_every_setting_has_one() {
        let rows = all();
        for (i, item) in rows.iter().enumerate() {
            assert!(!rows[..i].contains(item), "{item:?} twice");
        }
        let missing: Vec<_> = darner_game::settings::SETTINGS.iter().map(|s| s.key).filter(|&key| !rows.contains(&Item::Option(key))).collect();
        // (The corner the panel is in says the side as well; the fourth of AMD's upscalers is of no use with this card.)
        assert_eq!(missing, ["fsr4_int8", "panel_side"]);
    }

    #[test]
    fn every_row_is_something_this_program_has() {
        for item in all() {
            if let Item::Option(key) = item {
                let words = words(key);
                assert!(!words.label.is_empty() && words.label.chars().count() <= 34, "{key}: {}", words.label);
                let known = darner_game::settings::SETTINGS.iter().any(|s| s.key == key) || super::super::super::extra::start(key).is_some();
                assert!(known, "{key}");
            }
        }
    }
}
