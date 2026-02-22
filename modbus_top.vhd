library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.modbus_types.all;

entity modbus_top is
    port (
      
        clk_100mhz : in std_logic;
        rst_btn    : in std_logic;
       
        uart_rx_i  : in  std_logic;
        uart_tx_o  : out std_logic;
      
        leds_o     : out std_logic_vector(7 downto 0);
        
       
        switches_i : in std_logic_vector(15 downto 0)
    );
end entity;

architecture rtl of modbus_top is

    signal rx_data  : std_logic_vector(7 downto 0);
    signal rx_valid : std_logic;

    signal tx_data  : std_logic_vector(7 downto 0);
    signal tx_start : std_logic;
    signal tx_busy  : std_logic;
    
    signal coils_from_modbus   : std_logic_vector(7 downto 0);
   
    signal holding_read  : holding_regs_t;
    signal holding_write : holding_regs_t;
    signal holding_write_en : std_logic_vector(7 downto 0);
    signal holding_regs : holding_regs_t;

begin


    leds_o <= coils_from_modbus;
    
    
    process(clk_100mhz)
    begin
        if rising_edge(clk_100mhz) then
            if rst_btn = '1' then
                for i in 0 to 7 loop
                    holding_regs(i) <= (others => '0');
                end loop;
            else
              
                holding_regs(0) <= switches_i;
                
            
                for i in 1 to 7 loop
                    if holding_write_en(i) = '1' then
                        holding_regs(i) <= holding_write(i);
                    end if;
                end loop;
            end if;
        end if;
    end process;
    
   
    holding_read <= holding_regs;

    ------------------------------------------------------------------
    -- UART RX (Nandland)
    ------------------------------------------------------------------
    U_UART_RX : entity work.UART_RX
        generic map (
            g_CLKS_PER_BIT => 868
        )
        port map (
            i_Clock     => clk_100mhz,
            i_Rx_Serial => uart_rx_i,
            o_Rx_DV     => rx_valid,
            o_Rx_Byte   => rx_data
        );

    ------------------------------------------------------------------
    -- UART TX (Nandland)
    ------------------------------------------------------------------
    U_UART_TX : entity work.UART_TX
        generic map (
            g_CLKS_PER_BIT => 868
        )
        port map (
            i_Clock     => clk_100mhz,
            i_Tx_DV     => tx_start,
            i_Tx_Byte   => tx_data,
            o_Tx_Active => tx_busy,
            o_Tx_Serial => uart_tx_o,
            o_Tx_Done   => open
        );

    ------------------------------------------------------------------
    -- MODBUS RTU SLAVE
    ------------------------------------------------------------------
    U_MODBUS : entity work.modbus_rtu_slave
        generic map (
            SLAVE_ID => x"01",
            CLK_FREQ => 100_000_000
        )
        port map (
            clk      => clk_100mhz,
            rst      => rst_btn,

            rx_data  => rx_data,
            rx_valid => rx_valid,

            tx_data  => tx_data,
            tx_start => tx_start,
            tx_busy  => tx_busy,

            coils    => coils_from_modbus,
            holding_read  => holding_read,
            holding_write => holding_write,
            holding_write_en => holding_write_en
        );

end architecture;