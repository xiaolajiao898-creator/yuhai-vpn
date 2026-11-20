import React from 'react';
import ReactDOM from 'react-dom/client';
import { ConfigProvider } from 'antd';
import zhCN from 'antd/locale/zh_CN';
import {brandTheme} from './theme';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { App } from './App';

const qc = new QueryClient();

ReactDOM.createRoot(document.getElementById('root')!).render(
  <React.StrictMode>
    <ConfigProvider locale={zhCN} button={{autoInsertSpace:false}} theme={brandTheme}>
      <QueryClientProvider client={qc}>
        <App />
      </QueryClientProvider>
    </ConfigProvider>
  </React.StrictMode>,
);
