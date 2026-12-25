// Opcode tables from read-fonts 0.39.2 `src/tables/glyf/bytecode/opcode.rs`.

///|
let opcode_names_bytes : Bytes = b"SVTCA[y]\x00SVTCA[x]\x00SPVTCA[y]\x00SPVTCA[x]\x00SFVTCA[y]\x00SFVTCA[x]\x00SPVTL[||]\x00SPVTL[+]\x00SFVTL[||]\x00SFVTL[+]\x00SPVFS\x00SFVFS\x00GPV\x00GFV\x00SFVTPV\x00ISECT\x00SRP0\x00SRP1\x00SRP2\x00SZP0\x00SZP1\x00SZP2\x00SZPS\x00SLOOP\x00RTG\x00RTHG\x00SMD\x00ELSE\x00JMPR\x00SCVTCI\x00SSWCI\x00SSW\x00DUP\x00POP\x00CLEAR\x00SWAP\x00DEPTH\x00CINDEX\x00MINDEX\x00ALIGNPTS\x00INS_$28\x00UTP\x00LOOPCALL\x00CALL\x00FDEF\x00ENDF\x00MDAP[]\x00MDAP[rnd]\x00IUP[y]\x00IUP[x]\x00SHP[rp2]\x00SHP[rp1]\x00SHC[rp2]\x00SHC[rp1]\x00SHZ[rp2]\x00SHZ[rp1]\x00SHPIX\x00IP\x00MSIRP[]\x00MSIRP[rp0]\x00ALIGNRP\x00RTDG\x00MIAP[]\x00MIAP[rnd]\x00NPUSHB\x00NPUSHW\x00WS\x00RS\x00WCVTP\x00RCVT\x00GC[curr]\x00GC[orig]\x00SCFS\x00MD[curr]\x00MD[orig]\x00MPPEM\x00MPS\x00FLIPON\x00FLIPOFF\x00DEBUG\x00LT\x00LTEQ\x00GT\x00GTEQ\x00EQ\x00NEQ\x00ODD\x00EVEN\x00IF\x00EIF\x00AND\x00OR\x00NOT\x00DELTAP1\x00SDB\x00SDS\x00ADD\x00SUB\x00DIV\x00MUL\x00ABS\x00NEG\x00FLOOR\x00CEILING\x00ROUND[G]\x00ROUND[B]\x00ROUND[W]\x00ROUND[]\x00NROUND[G]\x00NROUND[B]\x00NROUND[W]\x00NROUND[]\x00WCVTF\x00DELTAP2\x00DELTAP3\x00DELTAC1\x00DELTAC2\x00DELTAC3\x00SROUND\x00S45ROUND\x00JROT\x00JROF\x00ROFF\x00INS_$7B\x00RUTG\x00RDTG\x00SANGW\x00AA\x00FLIPPT\x00FLIPRGON\x00FLIPRGOFF\x00INS_$83\x00INS_$84\x00SCANCTRL\x00SDPVTL[||]\x00SDPVTL[+]\x00GETINFO\x00IDEF\x00ROLL\x00MAX\x00MIN\x00SCANTYPE\x00INSTCTRL\x00INS_$8F\x00INS_$90\x00GETVARIATION\x00GETDATA\x00INS_$93\x00INS_$94\x00INS_$95\x00INS_$96\x00INS_$97\x00INS_$98\x00INS_$99\x00INS_$9A\x00INS_$9B\x00INS_$9C\x00INS_$9D\x00INS_$9E\x00INS_$9F\x00INS_$A0\x00INS_$A1\x00INS_$A2\x00INS_$A3\x00INS_$A4\x00INS_$A5\x00INS_$A6\x00INS_$A7\x00INS_$A8\x00INS_$A9\x00INS_$AA\x00INS_$AB\x00INS_$AC\x00INS_$AD\x00INS_$AE\x00INS_$AF\x00PUSHB[0]\x00PUSHB[1]\x00PUSHB[2]\x00PUSHB[3]\x00PUSHB[4]\x00PUSHB[5]\x00PUSHB[6]\x00PUSHB[7]\x00PUSHW[0]\x00PUSHW[1]\x00PUSHW[2]\x00PUSHW[3]\x00PUSHW[4]\x00PUSHW[5]\x00PUSHW[6]\x00PUSHW[7]\x00MDRP[G]\x00MDRP[B]\x00MDRP[W]\x00MDRP[]\x00MDRP[rG]\x00MDRP[rB]\x00MDRP[rW]\x00MDRP[r]\x00MDRP[mG]\x00MDRP[mB]\x00MDRP[mW]\x00MDRP[m]\x00MDRP[mrG]\x00MDRP[mrB]\x00MDRP[mrW]\x00MDRP[mr]\x00MDRP[pG]\x00MDRP[pB]\x00MDRP[pW]\x00MDRP[p]\x00MDRP[prG]\x00MDRP[prB]\x00MDRP[prW]\x00MDRP[pr]\x00MDRP[pmG]\x00MDRP[pmB]\x00MDRP[pmW]\x00MDRP[pm]\x00MDRP[pmrG]\x00MDRP[pmrB]\x00MDRP[pmrW]\x00MDRP[pmr]\x00MIRP[G]\x00MIRP[B]\x00MIRP[W]\x00MIRP[]\x00MIRP[rG]\x00MIRP[rB]\x00MIRP[rW]\x00MIRP[r]\x00MIRP[mG]\x00MIRP[mB]\x00MIRP[mW]\x00MIRP[m]\x00MIRP[mrG]\x00MIRP[mrB]\x00MIRP[mrW]\x00MIRP[mr]\x00MIRP[pG]\x00MIRP[pB]\x00MIRP[pW]\x00MIRP[p]\x00MIRP[prG]\x00MIRP[prB]\x00MIRP[prW]\x00MIRP[pr]\x00MIRP[pmG]\x00MIRP[pmB]\x00MIRP[pmW]\x00MIRP[pm]\x00MIRP[pmrG]\x00MIRP[pmrB]\x00MIRP[pmrW]\x00MIRP[pmr]"

///|
fn opcode_name(opcode : Int32) -> String {
  let target = opcode & 0xFF
  let b = opcode_names_bytes
  let len = b.length()
  let mut idx = 0
  let mut pos = 0
  while idx < target && pos < len {
    if b[pos] == b'\x00' {
      idx += 1
    }
    pos += 1
  }
  let sb = StringBuilder()
  while pos < len && b[pos] != b'\x00' {
    sb.write_char(b[pos].to_int().unsafe_to_char())
    pos += 1
  }
  sb.to_string()
}

///|
let opcode_lengths : ReadOnlyArray[Int32] = [
  1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
  1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
  1, 1, 1, 1, 1, 1, 1, 1, 1, 1, -1, -2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
  1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
  1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
  1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
  1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2, 3, 4, 5, 6, 7, 8, 9, 3, 5, 7, 9,
  11, 13, 15, 17, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
  1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
  1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
]
