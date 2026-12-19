import { Button } from '@heroui/button';
import type { Selection } from '@react-types/shared';
import { useLocalStorage } from '@uidotdev/usehooks';
import clsx from 'clsx';
import { useCallback, useEffect, useRef, useState } from 'react';
import toast from 'react-hot-toast';
import { IoDownloadOutline } from 'react-icons/io5';

import key from '@/const/key';
import { colorizeLogLevelWithTag } from '@/utils/terminal';

import WebUIManager, { Log } from '@/controllers/webui_manager';

import type { XTermRef } from '../xterm';
import XTerm from '../xterm';
import LogLevelSelect from './log_level_select';

const MAX_LOGS = 1000;

const matchesLevel = (level: string, selected: Selection) => {
  if (selected === 'all') return true;
  return selected.has(level);
};

const formatLogs = (logs: Log[], selected: Selection) => {
  const out: string[] = [];
  for (const log of logs) {
    if (matchesLevel(log.level, selected)) {
      out.push(colorizeLogLevelWithTag(log.message, log.level));
    }
  }
  return out.join('\r\n');
};

const RealTimeLogs = () => {
  const Xterm = useRef<XTermRef>(null);
  const dataRef = useRef<Log[]>([]);
  const logLevelRef = useRef<Selection>(new Set(['info', 'warn', 'error']));
  const hasVisibleRef = useRef(false);
  const [logLevel, setLogLevel] = useState<Selection>(
    new Set(['info', 'warn', 'error'])
  );
  const [backgroundImage] = useLocalStorage<string>(key.backgroundImage, '');
  const hasBackground = !!backgroundImage;

  const renderAll = useCallback((selected: Selection) => {
    const text = formatLogs(dataRef.current, selected);
    Xterm.current?.clear();
    hasVisibleRef.current = false;
    if (text) {
      Xterm.current?.write(text);
      hasVisibleRef.current = true;
    }
  }, []);

  const onDownloadLog = () => {
    const logContent = formatLogs(dataRef.current, logLevelRef.current);
    const blob = new Blob([logContent], { type: 'text/plain' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = 'napcat.log';
    a.click();
    URL.revokeObjectURL(url);
  };

  const onLogLevelChange = (value: Selection) => {
    setLogLevel(value);
    logLevelRef.current = value;
    renderAll(value);
  };

  useEffect(() => {
    let close: (() => void) | undefined;
    try {
      const source = WebUIManager.getRealTimeLogs((data) => {
        if (!data || data.length === 0) return;

        const prevLen = dataRef.current.length;
        dataRef.current.push(...data);

        let trimmed = false;
        if (dataRef.current.length > MAX_LOGS) {
          dataRef.current.splice(0, dataRef.current.length - MAX_LOGS);
          trimmed = true;
        }

        // When we trim the front, the terminal still contains removed lines.
        // Rebuild once to keep view consistent.
        if (trimmed) {
          renderAll(logLevelRef.current);
          return;
        }

        const appended: string[] = [];
        const currentLevel = logLevelRef.current;
        for (let i = prevLen; i < dataRef.current.length; i++) {
          const log = dataRef.current[i];
          if (matchesLevel(log.level, currentLevel)) {
            appended.push(colorizeLogLevelWithTag(log.message, log.level));
          }
        }

        if (appended.length > 0) {
          const chunk = appended.join('\r\n');
          Xterm.current?.write((hasVisibleRef.current ? '\r\n' : '') + chunk);
          hasVisibleRef.current = true;
        }
      });
      close = () => {
        source.close();
      };
    } catch (_error) {
      toast.error('获取实时日志失败');
    }

    return () => {
      close?.();
    };
  }, [renderAll]);

  return (
    <>
      <title>实时日志 - Shiroko-NapCat WebUI</title>
      <div className={clsx(
        'flex items-center gap-2 p-2 rounded-2xl border backdrop-blur-sm transition-all shadow-sm mb-4',
        hasBackground ? 'bg-white/20 dark:bg-black/10 border-white/40 dark:border-white/10' : 'bg-white/60 dark:bg-black/40 border-white/40 dark:border-white/10'
      )}
      >
        <LogLevelSelect
          selectedKeys={logLevel}
          onSelectionChange={onLogLevelChange}
        />
        <Button
          className='flex-shrink-0'
          onPress={onDownloadLog}
          startContent={<IoDownloadOutline className='text-lg' />}
          color='primary'
          variant='flat'
        >
          下载日志
        </Button>
      </div>
      <div className='flex-1 h-full overflow-hidden'>
        <XTerm ref={Xterm} />
      </div>
    </>
  );
};

export default RealTimeLogs;
