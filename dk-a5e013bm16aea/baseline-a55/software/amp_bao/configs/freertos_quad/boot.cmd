# U-Boot script: Bao with four embedded FreeRTOS guests.
#
# FPGA bitstream is optional at build time. Omit FPGA_RBF to iterate on
# collector / timer / GPIO guests without a core.rbf; the ILC worker then
# has no fabric. If fpga.rbf is on the FAT partition, load it; otherwise
# print a warning and still boot Bao.

echo "=== Agilex5 Bao four-FreeRTOS demo ==="

mmc dev 0
echo "Loading FPGA bitstream (fpga.rbf, if present)..."
if fatload mmc 0:1 0x88000000 fpga.rbf; then
    fpga load 0 0x88000000 ${filesize}
else
    echo "WARNING: no fpga.rbf — skipping FPGA load (ILC worker needs fabric)"
fi

echo "Loading Bao (four guests are embedded)..."
fatload mmc 0:1 0x90200000 bao.bin

bridge enable
wdt dev watchdog@10d00200
wdt stop
dcache off

echo "Booting Bao..."
go 0x90200000
