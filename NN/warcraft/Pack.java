import java.nio.file.*;
import java.io.*;
import java.util.*;
import java.nio.charset.StandardCharsets;
import java.nio.ByteBuffer;
import java.nio.ByteOrder;

// Use Grill's own MPQ library. Compile against the local JDK, then run on
// Wurst's bundled JRE (the library may require a newer JVM than javac).
public class Pack {
    static final Path build=Path.of("_build");
    static final Path notices=Path.of("NN/inference-only");
    static final Path source=build.resolve("classifier-base.w3x");
    static final Path target=build.resolve("Draw Contest.w3x");
    static final Path script=build.resolve("classifier-packed.lua");
    static final String key="war3map.lua";
    static final List<String> mapArt=List.of(
            "war3mapMap.blp","LoadingScreen.mdx","FullScreen.blp");
    static final String infoKey="war3map.w3i";

    static final Class<?> mpq=type("MpqArchive"), writer=type("MpqArchiveWriter"), opts=type("MpqWriteOptions");
    static Class<?> type(String name){
        try {return Class.forName("org.inwc3.jmpq."+name);}
        catch(Exception e){throw new IllegalStateException(e);}
    }
    static AutoCloseable open(Path p)throws Exception{
        return (AutoCloseable)mpq.getMethod("open",Path.class).invoke(null,p);
    }
    static byte[] read(Object archive,String name)throws Exception{
        return (byte[])mpq.getMethod("read",String.class).invoke(archive,name);
    }
    // The cached base map can predate the current build configuration. Keep
    // its metadata in sync even when packaging precompiled Lua.
    static String configuredAuthor() throws IOException {
        var match=java.util.regex.Pattern.compile("(?m)^  author:\\s*\"([^\"\\r\\n]+)\"[ \\t]*$")
            .matcher(Files.readString(Path.of("wurst.build")));
        if(!match.find())throw new IOException("Expected quoted buildMapData.author in wurst.build");
        return match.group(1);
    }
    static String configuredDescription() throws IOException {
        String text=Files.readString(Path.of("wurst.build"));
        var match=java.util.regex.Pattern.compile("(?m)^    description: \\|-\\r?\\n((?:      .*\\r?\\n)*)")
            .matcher(text);
        if(!match.find())throw new IOException("Expected scenarioData.description in wurst.build");
        StringBuilder description=new StringBuilder();
        for(String line:match.group(1).split("\\R",-1)){
            if(line.isEmpty())continue;
            if(!line.startsWith("      "))throw new IOException("Map description line is not indented");
            if(description.length()>0)description.append('\n');
            description.append(line.substring(6));
        }
        byte[] bytes=description.toString().getBytes(StandardCharsets.UTF_8);
        if(bytes.length==0||bytes.length>769)throw new IOException("Map description must be 1 to 769 bytes");
        return description.toString();
    }
    static int stringEnd(byte[] data,int start)throws IOException {
        for(int i=start;i<data.length;i++)if(data[i]==0)return i;
        throw new IOException("Malformed map metadata string");
    }
    static byte[] updateAuthor(byte[] info,String author)throws IOException {
        int version=ByteBuffer.wrap(info).order(ByteOrder.LITTLE_ENDIAN).getInt();
        // Reforged W3I adds four game-version integers before the map name.
        int nameStart=version>=28?28:12;
        int authorStart=stringEnd(info,nameStart)+1;
        int authorEnd=stringEnd(info,authorStart);
        ByteArrayOutputStream result=new ByteArrayOutputStream();
        result.write(info,0,authorStart);
        result.write(author.getBytes(StandardCharsets.UTF_8));
        result.write(info,authorEnd,info.length-authorEnd);
        return result.toByteArray();
    }
    static byte[] updateDescription(byte[] info,String description)throws IOException {
        int version=ByteBuffer.wrap(info).order(ByteOrder.LITTLE_ENDIAN).getInt();
        int nameStart=version>=28?28:12;
        int authorStart=stringEnd(info,nameStart)+1;
        int descriptionStart=stringEnd(info,authorStart)+1;
        int descriptionEnd=stringEnd(info,descriptionStart);
        ByteArrayOutputStream result=new ByteArrayOutputStream();
        result.write(info,0,descriptionStart);
        result.write(description.getBytes(StandardCharsets.UTF_8));
        result.write(info,descriptionEnd,info.length-descriptionEnd);
        return result.toByteArray();
    }
    // The base map is flagged as melee and does not use its saved forces.
    // The lobby then keeps blue and red on clans 1 and 2, puts a computer on
    // red, and parks the other slots in clan 0 until somebody takes them.
    static byte[] configureLobby(byte[] info) throws IOException {
        ByteBuffer buf=ByteBuffer.wrap(info).order(ByteOrder.LITTLE_ENDIAN);
        int version=buf.getInt(0);
        int pos=version>=28?28:12;
        for(int i=0;i<4;i++)pos=stringEnd(info,pos)+1;
        pos+=(8+4+2)*4;
        final int melee=0x4, fixedPlayers=0x20, customForces=0x40;
        buf.putInt(pos,(buf.getInt(pos)&~melee)|fixedPlayers|customForces);
        if(info[pos+4]<'A'||info[pos+4]>'Z')throw new IOException("Map flags were not followed by a tileset id");
        byte[] first="Player 1\u0000".getBytes(StandardCharsets.UTF_8);
        byte[] second="Player 2\u0000".getBytes(StandardCharsets.UTF_8);
        int name=indexOf(info,first);
        int stride=indexOf(info,second)-name;
        if(name<24||stride<40)throw new IOException("Missing the eight player slots");
        int origin=name-20;
        if(buf.getInt(origin-4)!=8)throw new IOException("Expected 8 player slots");
        for(int i=0;i<8;i++){
            int at=origin+i*stride;
            if(buf.getInt(at)!=i)throw new IOException("Unexpected player slot id "+buf.getInt(at));
            buf.putInt(at+4,1);
        }
        int forces=origin+8*stride;
        if(buf.getInt(forces)!=8)throw new IOException("Expected 8 forces");
        int cursor=forces+4;
        for(int i=0;i<8;i++){
            if(buf.getInt(cursor+4)!=(1<<i))throw new IOException("Force "+(i+1)+" does not contain only its own player");
            cursor+=8;
            cursor=stringEnd(info,cursor)+1;
        }
        return info;
    }
    // Scenario loading screen: the imported model, not the minimap texture.
    static byte[] setLoadingScreen(byte[] info) throws IOException {
        int version=ByteBuffer.wrap(info).order(ByteOrder.LITTLE_ENDIAN).getInt(0);
        int pos=version>=28?28:12;
        for(int i=0;i<4;i++)pos=stringEnd(info,pos)+1;
        pos+=(8+4+2)*4+4+1+8;
        ByteBuffer buf=ByteBuffer.wrap(info).order(ByteOrder.LITTLE_ENDIAN);
        if(buf.getInt(pos-8)!=-1||buf.getInt(pos-4)!=64)
            throw new IOException("Unexpected loading-screen header");
        int end=stringEnd(info,pos);
        byte[] path="LoadingScreen.mdx".getBytes(StandardCharsets.UTF_8);
        if(Arrays.equals(info,pos,end,path,0,path.length))return info;
        ByteArrayOutputStream result=new ByteArrayOutputStream();
        result.write(info,0,pos);
        result.write(path);
        result.write(info,end,info.length-end);
        return result.toByteArray();
    }
    static int indexOf(byte[] data,byte[] needle){
        outer: for(int i=0;i+needle.length<=data.length;i++){
            for(int j=0;j<needle.length;j++)if(data[i+j]!=needle[j])continue outer;
            return i;
        }
        return -1;
    }
    // Wurst's -exportw3o contains the complete compile-time object tables.
    // Split them into their native MPQ files for precompiled-Lua builds.
    static Map<String,byte[]> exportedObjects(Path path)throws IOException {
        byte[] data=Files.readAllBytes(path);
        ByteBuffer in=ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN);
        if(in.getInt()!=1)throw new IOException("Unexpected W3O version");
        Map<String,byte[]> objects=new LinkedHashMap<>();
        for(String ext:List.of("w3u","w3t","w3b","w3d","w3a","w3h","w3q")){
            int present=in.getInt();
            if(present==0)continue;
            if(present!=1)throw new IOException("Invalid W3O presence flag");
            int start=in.position();
            if(in.getInt()!=2)throw new IOException("Unexpected object file version for "+ext);
            boolean extra=ext.equals("w3d")||ext.equals("w3a")||ext.equals("w3q");
            for(int table=0;table<2;table++){
                int count=in.getInt();
                for(int i=0;i<count;i++){
                    in.getInt(); in.getInt();
                    int modifications=in.getInt();
                    for(int j=0;j<modifications;j++){
                        in.getInt(); int type=in.getInt();
                        if(extra){in.getInt(); in.getInt();}
                        if(type==3){while(in.get()!=0){}}
                        else if(type>=0&&type<=2)in.getInt();
                        else throw new IOException("Unknown object modification type: "+type);
                        in.getInt();
                    }
                }
            }
            objects.put("war3map."+ext,Arrays.copyOfRange(data,start,in.position()));
        }
        if(in.hasRemaining())throw new IOException("Unexpected data after W3O tables");
        return objects;
    }
    static Map<String,Path> paletteAssets() throws IOException {
        Map<String,Path> assets=new TreeMap<>();
        try(var paths=Files.list(Path.of("imports/PaletteUI"))){
            paths.filter(Files::isRegularFile).forEach(p->assets.put("PaletteUI\\"+p.getFileName(),p));
        }
        if(!assets.containsKey("PaletteUI\\Palette.toc") || !assets.containsKey("PaletteUI\\Palette.fdf")
                || !assets.containsKey("PaletteUI\\panel.blp") || !assets.containsKey("PaletteUI\\hue.blp") || assets.size()!=1772)
            throw new IOException("Missing palette UI resources; run PaletteAssets.py first");
        for(String lang:List.of("en","ru","es","it","de","ko","fr")){
            String file="Instructions_"+lang+".tga";
            Path instructions=Path.of("imports/RaceUI",file);
            if(!Files.isRegularFile(instructions))throw new IOException("Missing instruction texture: "+file);
            assets.put("RaceUI\\"+file,instructions);
        }
        Path commands=Path.of("imports/Units/CommandFunc.txt");
        if(!Files.isRegularFile(commands))throw new IOException("Missing command card override");
        assets.put("Units\\CommandFunc.txt",commands);
        assets.put("grid\\photo-solid.tga",Path.of("imports/grid/photo-solid.tga"));
        return assets;
    }
    static byte[] mergeImports(byte[] original, Set<String> paths)throws IOException {
        ByteBuffer in=ByteBuffer.wrap(original).order(ByteOrder.LITTLE_ENDIAN);
        int version=in.getInt(), count=in.getInt();
        if(version!=1)throw new IOException("Unexpected import table version");
        Set<String> existing=new HashSet<>();
        for(int i=0;i<count;i++){
            in.get(); int start=in.position(); while(in.get()!=0){}
            existing.add(new String(original,start,in.position()-start-1,StandardCharsets.UTF_8).toLowerCase(Locale.ROOT));
        }
        ByteArrayOutputStream extra=new ByteArrayOutputStream(); int added=0;
        for(String path:paths)if(!existing.contains(path.toLowerCase(Locale.ROOT))){
            extra.write(13);extra.write(path.getBytes(StandardCharsets.UTF_8));extra.write(0);added++;
        }
        ByteArrayOutputStream result=new ByteArrayOutputStream();
        result.write(ByteBuffer.allocate(8).order(ByteOrder.LITTLE_ENDIAN).putInt(version).putInt(count+added).array());
        result.write(original,8,original.length-8);extra.writeTo(result);
        return result.toByteArray();
    }
    static void assemble(byte[] lua)throws Exception{
        String code=new String(lua,StandardCharsets.UTF_8);
        for(String symbol:new String[]{"paSchedule(", "paPredict(", "captureField(", "beginClassification(", "function classify(", "function onBoardResult(", "paRegister(", "paReceive(", "paShow("})
            if(!code.contains(symbol))throw new IOException("Missing "+symbol);
        if(code.contains("HeartGrid") || code.contains("scoreKeys"))throw new IOException("Stale map");
        if(!code.contains("function startModeVote(") || !code.contains("PLAYER_COLOR_BLUE"))
            throw new IOException("Missing opening vote");
        if(!code.contains("function createGuideQuests(") || !code.contains("QuestSetDiscovered(") || !code.contains("QuestSetCompleted("))
            throw new IOException("Missing guide quests");
        if(!code.contains("function startRace(") || !code.contains("function onRaceCheck(")
                || !code.contains("function recordRaceResult(") || !code.contains("CreateMultiboard("))
            throw new IOException("Missing race controls or standings");
        if(!code.contains("function startRoundIntro(") || !code.contains("function finishRoundIntro(")
                || !code.contains("EnableUserControl(false)") || !code.contains("function prepareRace("))
            throw new IOException("Missing post-vote cinematic");
        if(!code.contains("function castRestartVote(") || !code.contains("function stopRace(")
                || !code.contains("function restartModeVote("))
            throw new IOException("Missing restart voting");
        if (!code.contains("photoRegister(") || !code.contains("photoBeginScoring(") || !code.contains("\"-photo\"")
                || !code.contains("photoSetDrawing(") || !code.contains("photoResults(")
                || code.contains("\"-compare\"") || code.contains("\"-next\""))
            throw new IOException("Stale Repeat mode round controls");
        for(String symbol:new String[]{"creativeRegister(", "creativeStart(", "creativeBeginDrawing(", "creativeStop(", "function raceWord("})
            if(!code.contains(symbol))throw new IOException("Missing Creative mode binding: "+symbol);
        // Refresh the samples on every pack, including precompiled Lua builds.
        var converter=new ProcessBuilder("NN/build/python-gpu/python.exe","NN/warcraft/PhotoTemplates.py")
            .inheritIO().start();
        if(converter.waitFor()!=0)throw new IOException("TGA conversion failed");
        Files.write(build.resolve("classifier-functions.lua"),lua);
        try(var out=new BufferedOutputStream(Files.newOutputStream(script))){
            Files.copy(Path.of("lua/pre_pixelart.lua"),out);
            if(!code.contains("PixelGrid_rgb_storage ="))
                throw new IOException("PixelGrid storage changed, check the scorePixelArt binding");
            Files.copy(Path.of("lua/pre_score.lua"),out);
            List<Path> photos;
            try(var entries=Files.list(Path.of("imports/Photo"))) {
                photos=entries.filter(Files::isRegularFile).filter(p->p.getFileName().toString().toLowerCase(Locale.ROOT).endsWith(".tga")).sorted().toList();
            }
            if(photos.isEmpty()) throw new IOException("Add at least one TGA to imports/Photo");
            out.write("\nPHOTO_ASSETS={\n".getBytes(StandardCharsets.UTF_8));
            for(Path photo:photos) {
                String name=photo.getFileName().toString();
                if(!name.matches("[A-Za-z0-9 _.-]+")) throw new IOException("Unsupported photo filename: "+name);
                out.write(("\"Photo\\\\"+name+"\",\n").getBytes(StandardCharsets.UTF_8));
            }
            out.write("}\n".getBytes(StandardCharsets.UTF_8));
            Files.copy(build.resolve("photo-samples.lua"),out);
            Files.copy(Path.of("lua/pre_surface.lua"),out);
            Files.copy(Path.of("lua/pre_photo.lua"),out);
            Files.copy(Path.of("lua/pre_creative.lua"),out);
            out.write(lua);
        }
    }
    public static void main(String[] args)throws Exception{
        // Optional precompiled Lua, generated against the base map's JASS config.
        // Provide the Wurst W3O export whenever object definitions changed.
        // The terrain must still match the base map.
        if(args.length>2)throw new IllegalArgumentException("Usage: Pack [compiled.lua [objects.w3o]]");
        Map<String,byte[]> objects=args.length==2?exportedObjects(Path.of(args[1])):Map.of();
        Map<String,Path> assets=paletteAssets();
        // The archived textures must match the exact files sampled for comparison,
        // even when refreshing photos without recompiling the Wurst sources.
        try(var entries=Files.list(Path.of("imports/Photo"))){
            entries.filter(Files::isRegularFile)
                .filter(p->p.getFileName().toString().toLowerCase(Locale.ROOT).endsWith(".tga"))
                .forEach(p->assets.put("Photo\\"+p.getFileName(),build.resolve("photo480").resolve(p.getFileName())));
        }
        byte[] imports,metadata;
        String author=configuredAuthor();
        try(var archive=open(source)){
            assemble(args.length>=1 ? Files.readAllBytes(Path.of(args[0])) : read(archive,key));
            byte[] unitData=objects.containsKey("war3map.w3u")?objects.get("war3map.w3u"):read(archive,"war3map.w3u");
            byte[] abilityData=objects.containsKey("war3map.w3a")?objects.get("war3map.w3a"):read(archive,"war3map.w3a");
            if(!new String(unitData,StandardCharsets.UTF_8).contains("AM09") || !new String(abilityData,StandardCharsets.UTF_8).contains("AM09"))
                throw new IOException("Clear-field ability missing: regenerate object data or supply the W3O export");
            Object options=opts.getMethod("defaults").invoke(null);
            options=opts.getMethod("withPrefix",boolean.class).invoke(options,true);
            Object w=writer.getMethod("from",mpq,opts).invoke(null,archive,options);
            writer.getMethod("put",String.class,Path.class).invoke(w,key,script);
            for(String art:mapArt){
                Path file=build.resolve(art);
                if(!Files.isRegularFile(file))throw new IOException("Missing map art: "+art);
                writer.getMethod("put",String.class,Path.class).invoke(w,art,file);
            }
            metadata=setLoadingScreen(configureLobby(updateDescription(updateAuthor(read(archive,infoKey),author),configuredDescription())));
            writer.getMethod("put",String.class,byte[].class).invoke(w,infoKey,metadata);
            for(var object:objects.entrySet())writer.getMethod("put",String.class,byte[].class).invoke(w,object.getKey(),object.getValue());
            for(var asset:assets.entrySet())writer.getMethod("put",String.class,Path.class).invoke(w,asset.getKey(),asset.getValue());
            imports=mergeImports(read(archive,"war3map.imp"),assets.keySet());
            writer.getMethod("put",String.class,byte[].class).invoke(w,"war3map.imp",imports);
            for(String file:List.of("NOTICE.txt","LICENSE-Apache-2.0.txt","TRAINING-NOTICE.md"))
                writer.getMethod("put",String.class,Path.class).invoke(w,"Classifier\\"+file,notices.resolve(file));
            writer.getMethod("put",String.class,Path.class).invoke(w,"Classifier\\README.md",Path.of("NN/warcraft/README.md"));
            try(var out=Files.newOutputStream(target)){
                writer.getMethod("save",OutputStream.class).invoke(w,out);
            }
        }
        try(var check=open(target);var original=open(source)){
            byte[] actual=read(check,key);
            if(!Arrays.equals(actual,Files.readAllBytes(script)))throw new IOException("Script verification failed");
            if(!Arrays.equals(read(check,"war3map.imp"),imports))throw new IOException("Import table verification failed");
            if(!Arrays.equals(read(check,infoKey),metadata))throw new IOException("Map author verification failed");
            for(var object:objects.entrySet())if(!Arrays.equals(read(check,object.getKey()),object.getValue()))
                throw new IOException("Object data verification failed: "+object.getKey());
            for(var asset:assets.entrySet())if(!Arrays.equals(read(check,asset.getKey()),Files.readAllBytes(asset.getValue())))
                throw new IOException("Palette asset verification failed: "+asset.getKey());
            for(Object name:(List<?>)mpq.getMethod("names").invoke(original)){
                if(!key.equals(name) && !infoKey.equalsIgnoreCase(name.toString()) && !"war3map.imp".equalsIgnoreCase(name.toString()) && !mapArt.contains(name.toString()) && !assets.containsKey(name.toString()) && !objects.containsKey(name.toString()) && !Arrays.equals(read(check,name.toString()),read(original,name.toString())))
                    throw new IOException("Map asset changed: "+name);
            }
            for(String art:mapArt)if(!Arrays.equals(read(check,art),Files.readAllBytes(build.resolve(art))))
                throw new IOException("Map art verification failed: "+art);
            System.out.println("Verified "+target+" ("+Files.size(target)+" bytes), author: "+author+", 8 open slots in separate forces");
        }
    }
}


