import {theme, type ThemeConfig} from 'antd';

// 后台和 App、官网用同一套品牌色：主按钮青柠底墨绿字，链接和选中用米白底上的绿色，正文墨绿。
export const brandTheme: ThemeConfig = {
  algorithm: theme.defaultAlgorithm,
  token: {
    colorPrimary: '#3f6b10',
    colorLink: '#3f6b10',
    colorText: '#14201c',
    colorTextSecondary: '#5e6a62',
    colorBorder: '#e2dacb',
    colorBorderSecondary: '#ece5d8',
    colorBgLayout: '#f5f0e6',
    colorBgContainer: '#fffdf8',
    colorBgElevated: '#fffdf8',
    colorSuccess: '#3f7a4a',
    colorWarning: '#a66a00',
    colorError: '#c2453a',
    borderRadius: 10,
    fontFamily: "-apple-system, BlinkMacSystemFont, 'PingFang SC', 'Noto Sans SC', 'Segoe UI', sans-serif",
  },
  components: {
    Button: {
      colorPrimary: '#bbef68',
      colorPrimaryHover: '#aee15a',
      colorPrimaryActive: '#8dbf3f',
      primaryColor: '#14201c',
      primaryShadow: '0 4px 12px rgba(141, 191, 63, 0.30)',
      fontWeight: 600,
    },
    Table: {headerBg: '#f8f4ec', rowHoverBg: '#f6f1e6'},
  },
};
