import serial
import struct
import sys
import time

# ================= CONFIG =================
PORT = "COM6"        # <-- schimbă (ex: COM3, /dev/ttyUSB1)
BAUD = 115200
SLAVE_ID = 0x01
TIMEOUT = 1.0
# =========================================

def crc16(data: bytes) -> int:
    crc = 0xFFFF
    for b in data:
        crc ^= b
        for _ in range(8):
            if crc & 1:
                crc = (crc >> 1) ^ 0xA001
            else:
                crc >>= 1
    return crc & 0xFFFF

def send_frame(ser, frame: bytes):
    crc = crc16(frame)
    frame += struct.pack("<H", crc)
    print(f"TX: {frame.hex(' ')}")
    ser.write(frame)
    time.sleep(0.1)
    resp = ser.read(64)
    print(f"RX: {resp.hex(' ')}")
    return resp

def read_coils(ser, addr, qty):
    """FC01: Read Coils - citește starea LED-urilor"""
    frame = struct.pack(">B B H H", SLAVE_ID, 0x01, addr, qty)
    resp = send_frame(ser, frame)
    if len(resp) >= 5:
        coils_byte = resp[3]
        print(f"Coils value: 0x{coils_byte:02X} = 0b{coils_byte:08b}")
        for i in range(8):
            print(f"  LED{i}: {'ON' if (coils_byte & (1<<i)) else 'OFF'}")
    else:
        print("No valid response")

def read_holding(ser, addr):
    """FC03: Read Holding Register - citește valoarea unui registru"""
    frame = struct.pack(">B B H H", SLAVE_ID, 0x03, addr, 1)
    resp = send_frame(ser, frame)
    if len(resp) >= 7:
        value = (resp[3] << 8) | resp[4]
        print(f"Holding register[{addr}] = {value} (0x{value:04X})")
        if addr == 0:
            print(f"  Switches: 0b{value:016b}")
    else:
        print("No valid response")

def write_single_coil(ser, addr, state):
    """FC05: Write Single Coil - controlează un LED individual"""
    value = 0xFF00 if state else 0x0000
    frame = struct.pack(">B B H H", SLAVE_ID, 0x05, addr, value)
    resp = send_frame(ser, frame)
    if len(resp) >= 6:
        print(f"Coil {addr} set to {'ON' if state else 'OFF'}")
    else:
        print("No response")

def write_holding(ser, addr, value):
    """FC06: Write Holding Register - scrie în registru (doar 1-7)"""
    if addr == 0:
        print("WARNING: Register 0 is read-only (connected to switches)")
        return
    frame = struct.pack(">B B H H", SLAVE_ID, 0x06, addr, value)
    resp = send_frame(ser, frame)
    if len(resp) >= 6:
        print(f"Write acknowledged: Register[{addr}] = {value}")
    else:
        print("No response")

def main():
    try:
        ser = serial.Serial(
            PORT,
            BAUD,
            bytesize=8,
            parity='N',
            stopbits=1,
            timeout=TIMEOUT
        )
        print(f"Connected to {PORT} at {BAUD} baud")
    except Exception as e:
        print("Serial error:", e)
        sys.exit(1)

    print("\n" + "="*50)
    print("  Modbus RTU FPGA Test CLI")
    print("="*50)
    print("Hardware mapping:")
    print("  - LEDs (0-7)    → Coils (FC01 read, FC05 write)")
    print("  - Switches[15:0] → Holding Reg 0 (FC03 read only)")
    print("  - Holding Regs 1-7 → FC03 read, FC06 write")
    print("="*50)

    while True:
        print("\n" + "-"*50)
        print("Choose function:")
        print("1 - Read Coils (FC01) - Read LED states")
        print("2 - Read Holding Register (FC03) - Read register value")
        print("3 - Write Holding Register (FC06) - Write to reg 1-7")
        print("4 - Write Single Coil (FC05) - Control individual LED")
        print("5 - Read ALL Switches (FC03 addr=0)")
        print("q - Quit")
        print("-"*50)

        cmd = input("> ").strip()

        try:
            if cmd == "1":
                addr = int(input("Coil start address (0-7): ") or "0")
                qty = int(input("Quantity (1-8): ") or "8")
                read_coils(ser, addr, qty)

            elif cmd == "2":
                addr = int(input("Register address (0-7): "))
                read_holding(ser, addr)

            elif cmd == "3":
                addr = int(input("Register address (1-7, NOT 0): "))
                val = int(input("Value (0-65535): "))
                write_holding(ser, addr, val)

            elif cmd == "4":
                addr = int(input("Coil/LED number (0-7): "))
                state = input("State (1=ON, 0=OFF): ").strip() == "1"
                write_single_coil(ser, addr, state)

            elif cmd == "5":
                print("Reading switches value from Register 0...")
                read_holding(ser, 0)

            elif cmd.lower() == "q":
                break

            else:
                print("Invalid option")

        except ValueError as e:
            print(f"Input error: {e}")
        except Exception as e:
            print(f"Error: {e}")

    ser.close()
    print("Disconnected.")

if __name__ == "__main__":
    main()