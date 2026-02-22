library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity UART_TX is
  generic (
    g_CLKS_PER_BIT : integer := 868
  );
  port (
    i_Clock    : in  std_logic;
    i_Tx_DV    : in  std_logic;
    i_Tx_Byte  : in  std_logic_vector(7 downto 0);
    o_Tx_Active: out std_logic;
    o_Tx_Serial: out std_logic;
    o_Tx_Done  : out std_logic
  );
end UART_TX;

architecture Behavioral of UART_TX is

  type t_SM_Main is (s_IDLE, s_TX_START_BIT, s_TX_DATA_BITS, s_TX_STOP_BIT, s_CLEANUP);
  signal r_SM_Main : t_SM_Main := s_IDLE;

  signal r_Clock_Count : integer range 0 to g_CLKS_PER_BIT-1 := 0;
  signal r_Bit_Index   : integer range 0 to 7 := 0;
  signal r_Tx_Data     : std_logic_vector(7 downto 0) := (others => '0');
  signal r_Tx_Active   : std_logic := '0';
  signal r_Tx_Serial  : std_logic := '1';
  signal r_Tx_Done    : std_logic := '0';

begin

  o_Tx_Active <= r_Tx_Active;
  o_Tx_Serial <= r_Tx_Serial;
  o_Tx_Done   <= r_Tx_Done;

  process(i_Clock)
  begin
    if rising_edge(i_Clock) then
      case r_SM_Main is

        when s_IDLE =>
          r_Tx_Serial <= '1';
          r_Tx_Done <= '0';
          r_Clock_Count <= 0;
          r_Bit_Index <= 0;

          if i_Tx_DV = '1' then
            r_Tx_Active <= '1';
            r_Tx_Data <= i_Tx_Byte;
            r_SM_Main <= s_TX_START_BIT;
          end if;

        when s_TX_START_BIT =>
          r_Tx_Serial <= '0';
          if r_Clock_Count < g_CLKS_PER_BIT-1 then
            r_Clock_Count <= r_Clock_Count + 1;
          else
            r_Clock_Count <= 0;
            r_SM_Main <= s_TX_DATA_BITS;
          end if;

        when s_TX_DATA_BITS =>
          r_Tx_Serial <= r_Tx_Data(r_Bit_Index);
          if r_Clock_Count < g_CLKS_PER_BIT-1 then
            r_Clock_Count <= r_Clock_Count + 1;
          else
            r_Clock_Count <= 0;
            if r_Bit_Index < 7 then
              r_Bit_Index <= r_Bit_Index + 1;
            else
              r_Bit_Index <= 0;
              r_SM_Main <= s_TX_STOP_BIT;
            end if;
          end if;

        when s_TX_STOP_BIT =>
          r_Tx_Serial <= '1';
          if r_Clock_Count < g_CLKS_PER_BIT-1 then
            r_Clock_Count <= r_Clock_Count + 1;
          else
            r_Tx_Done <= '1';
            r_Clock_Count <= 0;
            r_SM_Main <= s_CLEANUP;
          end if;

        when s_CLEANUP =>
          r_Tx_Active <= '0';
          r_SM_Main <= s_IDLE;

        when others =>
          r_SM_Main <= s_IDLE;

      end case;
    end if;
  end process;

end architecture;
