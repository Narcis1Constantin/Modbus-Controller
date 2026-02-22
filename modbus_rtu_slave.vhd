library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

package modbus_types is
    type holding_regs_t is array (0 to 7) of std_logic_vector(15 downto 0);
end package;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.modbus_types.all;

entity modbus_rtu_slave is
    generic (
        SLAVE_ID : std_logic_vector(7 downto 0) := x"01";
        CLK_FREQ : integer := 100_000_000
    );
    port (
        clk      : in std_logic;
        rst      : in std_logic;

        rx_data  : in  std_logic_vector(7 downto 0);
        rx_valid : in  std_logic;

        tx_data  : out std_logic_vector(7 downto 0);
        tx_start : out std_logic;
        tx_busy  : in  std_logic;

        -- Schimbat: coils este OUT (scris de Modbus)
        coils    : out std_logic_vector(7 downto 0);
        -- Schimbat: holding_read este IN (citit de Modbus)
        holding_read  : in holding_regs_t;
        -- Schimbat: holding_write este OUT (scris de Modbus)
        holding_write : out holding_regs_t;
        -- Semnal de validare pentru write
        holding_write_en : out std_logic_vector(7 downto 0)
    );
end entity;

architecture rtl of modbus_rtu_slave is

    type state_t is (IDLE, RECV, PROCESS_DATA, SEND);
    signal state : state_t := IDLE;

    type buf_t is array (0 to 31) of std_logic_vector(7 downto 0);
    signal rx_buf : buf_t;
    signal tx_buf : buf_t;

    signal rx_len : integer range 0 to 31 := 0;
    signal tx_len : integer range 0 to 31 := 0;
    signal tx_idx : integer range 0 to 31 := 0;

    signal timeout_cnt : integer := 0;
    constant TIMEOUT_VAL : integer := 400000;
    
    signal coils_reg : std_logic_vector(7 downto 0) := (others => '0');
    signal holding_write_reg : holding_regs_t := (others => (others => '0'));
    signal tx_start_reg : std_logic := '0';

    -- CRC16 Modbus
    function crc16_update(
        crc  : unsigned(15 downto 0);
        data : std_logic_vector(7 downto 0)
    ) return unsigned is
        variable c : unsigned(15 downto 0) := crc;
    begin
     c := c xor resize(unsigned(data), 16);
        for j in 0 to 7 loop
            if c(0) = '1' then
                c := shift_right(c,1) xor to_unsigned(16#A001#,16);
            else
                c := shift_right(c,1);
            end if;
        end loop;
        return c;
    end function;

begin

    coils <= coils_reg;
    holding_write <= holding_write_reg;
    tx_start <= tx_start_reg;

    process(clk)
        variable idx   : integer;
        variable crc   : unsigned(15 downto 0);
        variable tmp16 : std_logic_vector(15 downto 0);
    begin
        if rising_edge(clk) then
            if rst = '1' then
                state <= IDLE;
                rx_len <= 0;
                tx_len <= 0;
                tx_idx <= 0;
                tx_start_reg <= '0';
                timeout_cnt <= 0;
                coils_reg <= (others => '0');
                holding_write_en <= (others => '0');
                -- Initialize buffers
                for i in 0 to 31 loop
                    tx_buf(i) <= (others => '0');
                    rx_buf(i) <= (others => '0');
                end loop;
            else
                -- Don't automatically clear tx_start - let SEND state manage it
                holding_write_en <= (others => '0');

                case state is

                    when IDLE =>
                        rx_len <= 0;
                        tx_start_reg <= '0';
                        if rx_valid = '1' then
                            rx_buf(0) <= rx_data;
                            rx_len <= 1;
                            timeout_cnt <= 0;
                            state <= RECV;
                        end if;

                    when RECV =>
                        if rx_valid = '1' then
                            rx_buf(rx_len) <= rx_data;
                            rx_len <= rx_len + 1;
                            timeout_cnt <= 0;
                        else
                            if timeout_cnt < TIMEOUT_VAL then
                                timeout_cnt <= timeout_cnt + 1;
                            else
                                state <= PROCESS_DATA;
                            end if;
                        end if;

                    when PROCESS_DATA =>
                        if rx_len >= 8 and rx_buf(0) = SLAVE_ID then

                            -- ===== CRC CHECK =====
                            crc := x"FFFF";
                            for i in 0 to 31 loop
                                if i <= rx_len-3 then
                                    crc := crc16_update(crc, rx_buf(i));
                                end if;
                            end loop;

                            if rx_buf(rx_len-2) = std_logic_vector(crc(7 downto 0)) and
                               rx_buf(rx_len-1) = std_logic_vector(crc(15 downto 8)) then

                                idx := to_integer(unsigned(rx_buf(3)));

                                case rx_buf(1) is

                                    -- FC01: Read Coils
                                    when x"01" =>
                                        tx_buf(0) <= SLAVE_ID;
                                        tx_buf(1) <= x"01";
                                        tx_buf(2) <= x"01";
                                        tx_buf(3) <= coils_reg;
                                        tx_len <= 4;

                                    -- FC03: Read Holding Register
                                    when x"03" =>
                                        tx_buf(0) <= SLAVE_ID;
                                        tx_buf(1) <= x"03";
                                        tx_buf(2) <= x"02";
                                        tx_buf(3) <= holding_read(idx)(15 downto 8);
                                        tx_buf(4) <= holding_read(idx)(7 downto 0);
                                        tx_len <= 5;
                                        
                                    -- FC05: Write Single Coil
                                    when x"05" =>
                                        -- Write coil based on address in rx_buf(3)
                                        if unsigned(rx_buf(4)) = x"FF" then
                                            coils_reg(idx) <= '1';
                                        else
                                            coils_reg(idx) <= '0';
                                        end if;
                                        
                                        for i in 0 to 5 loop
                                            tx_buf(i) <= rx_buf(i);
                                        end loop;
                                        tx_len <= 6;

                                    -- FC06: Write Single Register
                                    when x"06" =>
                                        tmp16(15 downto 8) := rx_buf(4);
                                        tmp16(7 downto 0)  := rx_buf(5);
                                        holding_write_reg(idx) <= tmp16;
                                        holding_write_en(idx) <= '1';

                                        for i in 0 to 5 loop
                                            tx_buf(i) <= rx_buf(i);
                                        end loop;
                                        tx_len <= 6;

                                    when others =>
                                        tx_len <= 0;
                                end case;

                                -- ===== APPEND CRC TO RESPONSE =====
                                crc := x"FFFF";
                                for i in 0 to 31 loop
                                    if i < tx_len then
                                        crc := crc16_update(crc, tx_buf(i));
                                    end if;
                                end loop;

                                tx_buf(tx_len)   <= std_logic_vector(crc(7 downto 0));
                                tx_buf(tx_len+1) <= std_logic_vector(crc(15 downto 8));
                                tx_len <= tx_len + 2;

                                tx_idx <= 0;
                                state <= SEND;
                            else
                                state <= IDLE;
                            end if;
                        else
                            state <= IDLE;
                        end if;

                    when SEND =>
                        if tx_idx < tx_len then
                            if tx_busy = '0' and tx_start_reg = '0' then
                             
                                tx_data <= tx_buf(tx_idx);
                                tx_start_reg <= '1';
                            elsif tx_busy = '1' and tx_start_reg = '1' then
                              
                                tx_start_reg <= '0';
                                tx_idx <= tx_idx + 1;
                            end if;
                        else
                            tx_start_reg <= '0';
                            state <= IDLE;
                        end if;

                end case;
            end if;
        end if;
    end process;

end architecture;