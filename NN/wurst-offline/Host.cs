using System;
using System.IO;
using System.Buffers.Binary;
using V = System.Numerics.Vector<float>;

public static partial class PixelArtClassifier {
    public static string ModelPath = "pixelart.bin";
    sealed class Grid : PixelGrid {
        readonly int[][] data;
        public Grid(int[][] pixels) { data=pixels; }
        public int height() => data.Length;
        public int width(int y) => data[y]?.Length ?? -1;
        public int pixel(int y,int x) => data[y][x];
    }
    static readonly object gate = new object();
    public static string Classify(int[][] pixels,string language=null) {
        lock(gate) {
            PixelGrid grid = pixels==null ? null : new Grid(pixels);
            try { return language==null ? classify(grid) : classify(grid,language); }
            finally { stream=null; }
        }
    }

    static byte[] stream;
    static int index;
    static void openModel() {
        stream=File.ReadAllBytes(ModelPath);
        index=0;
    }
    static void finishModel() {
        if(index!=stream.Length) throw new InvalidDataException("Trailing model data");
        stream=null;
    }
    static int readU16() {
        int i=index;
        index+=2;
        return (stream[i]<<8)|stream[i+1];
    }
    static float highFloat(int bits) => BitConverter.Int32BitsToSingle(bits<<16);
    static float readFloat() {
        int bits=BinaryPrimitives.ReadInt32BigEndian(stream.AsSpan(index,4));
        index+=4;
        return BitConverter.Int32BitsToSingle(bits);
    }
    // DataInputStream.readUTF counts bytes and encodes UTF-16 code units,
    // including modified NUL and separate surrogate halves.
    static string readUTF() {
        int length=readU16(), end=index+length, n=0;
        if(end>stream.Length) throw new EndOfStreamException();
        char[] chars=new char[length];
        while(index<end) {
            int a=stream[index++];
            if(a<128) chars[n++]=(char)a;
            else {
                if(a<192 || a>=240) throw new InvalidDataException();
                int count=a<224?1:2, code=a & (count==1?31:15);
                while(count-->0) {
                    if(index>=end || (stream[index]&192)!=128) throw new InvalidDataException();
                    code=(code<<6)|(stream[index++]&63);
                }
                chars[n++]=(char)code;
            }
        }
        return new string(chars,0,n);
    }
    static int lowRGB(int packed) => packed & 0xffffff;
    static float f(double x) => (float)x;
    static int trunc(double x) => (int)x;
    static double exp64(double x) => Math.Exp(x);
    static double sqrt64(double x) => Math.Sqrt(x);
    static string trimLower(string s) {
        int i=0,j=s.Length;
        while(i<j && s[i]<=32) i++;
        while(i<j && s[j-1]<=32) j--;
        return s.Substring(i,j-i).ToLowerInvariant();
    }
    static void fail(string message) => throw new ArgumentException(message);
}
