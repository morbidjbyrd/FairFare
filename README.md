<p align="center"><img src=".github/logo.png" alt="Journey Rides logo" width="200"></p>

# Journey Rides

Journey Rides was called FairFare until version 2.2.0. It is not related to the leveling guide addon named Journey.

A World of Warcraft Forever addon for finding and booking summons. Pick where you want to go, compare what each driver charges, and send your request with one tap. You pay the driver in the game, in gold. Warlocks can be drivers, and Mages can deliver conjured food and water or sell portals to their cities.

**This is a modified version of Wuber.** [Wuber](https://www.curseforge.com/wow/addons/wuber) was created by Anita Lift, who did the great majority of the work here ([source code](https://github.com/WuberAddon/wuber)). Journey Rides is unofficial. Please don't send Journey Rides problems to Wuber's author.

## What is different from Wuber

- The lowest price is listed first. The 4:20pm hour, very low fares and the addon author's own characters get no place of their own in the list.
- The VIG rank is removed, with its gold look. (Older versions of Wuber listed VIG drivers above cheaper ones.)
- The Advertise buttons, and the advert that could go out when a driver opened, are removed.
- The thank-you whisper, the hidden messages telling your guild and group which drivers you know, and the automatic whisper to people asking for a summon in public chat all start switched off. You can switch each one on.
- The game's own sounds are used instead of Wuber's sound files.
- The Portals tab is new: a Mage offers the city portals they know at their own price, and a rider orders one. It only works between players who both have Journey Rides or FairFare 2.1.0.
- If Wuber or the old FairFare is also installed, Journey Rides waits and asks which one you want to use.
- Links to Wuber's website, Discord and Helper app, and Wuber's update notices, are removed.

Journey Rides 2.2.0 is based on Wuber 4.2.0, which its author has called the last version.

[MODIFIED.txt](MODIFIED.txt) has the full list.

## Good to know

- Journey Rides uses the same hidden network as Wuber, so you see drivers and riders from both addons. That is why many names inside the code still say Wuber.
- The list puts available drivers first, then sorts by price. One-tap booking treats prices that are close together as equal, so riders are shared between drivers.
- Version 2.2.0 is a test version and has only been tested outside the game so far, so please report anything odd.

## Installing from here

1. Click **Code**, then **Download ZIP**, and unzip it.
2. Rename the unzipped folder to exactly `JourneyRides`. The game will not load it under another name.
3. Move that folder into the `Interface/AddOns` folder of your WoW Forever installation.
   To bring your FairFare settings along, delete the old `FairFare` folder there and put a copy of `OldSettings` in its place, renamed to `FairFare`. (The packaged download already does this.)
4. Restart the game and type `/ride`.

## License

[GNU General Public License version 3](LICENSE), the same license as Wuber.
