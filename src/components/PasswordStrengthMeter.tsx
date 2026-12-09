import React from 'react';
import { LanguageCode } from '../locales/i18n';
import { evaluatePasswordStrength, PASSWORD_MIN_LENGTH } from '../utils/authValidation';

interface PasswordStrengthMeterProps {
  password: string;
  language?: LanguageCode;
  compact?: boolean;
}

export const PasswordStrengthMeter: React.FC<PasswordStrengthMeterProps> = ({
  password,
  language = 'vi',
  compact = false,
}) => {
  const evalResult = evaluatePasswordStrength(password, language);
  const { score, label, colorClass, textClass, checks } = evalResult;

  const items = [
    {
      key: 'len',
      met: checks.minLength && checks.maxLength,
      text: language === 'vi' ? `${PASSWORD_MIN_LENGTH}+ ký tự` : `${PASSWORD_MIN_LENGTH}+ chars`,
      optional: false,
    },
    {
      key: 'letter',
      met: checks.hasLetter,
      text: compact
        ? (language === 'vi' ? 'Chữ' : 'Letters')
        : (language === 'vi' ? 'Có chữ cái' : 'Letters'),
      optional: false,
    },
    {
      key: 'number',
      met: checks.hasNumber,
      text: compact
        ? (language === 'vi' ? 'Số' : 'Numbers')
        : (language === 'vi' ? 'Có chữ số' : 'Numbers'),
      optional: false,
    },
    {
      key: 'special',
      met: checks.hasSpecial,
      text: compact
        ? (language === 'vi' ? 'Ký tự đặc biệt' : 'Symbol')
        : language === 'vi'
        ? 'Ký tự đặc biệt (!@#$...) · gợi ý'
        : 'Special char (!@#$...) · optional',
      optional: true,
    },
  ];

  return (
    <div className={compact ? 'mt-1.5 space-y-1.5' : 'mt-2 space-y-2'}>
      {password.length > 0 && (
        <div className="space-y-1">
          <div className="grid grid-cols-4 gap-1.5">
            {[1, 2, 3, 4].map((step) => (
              <div
                key={step}
                className={`h-1 rounded-full transition-colors duration-200 ${
                  score >= step ? colorClass : 'bg-white/[0.08]'
                }`}
              />
            ))}
          </div>
          <div className="flex items-center justify-between text-[11px]">
            <span className="text-zinc-500">
              {language === 'vi' ? 'Mức độ bảo mật' : 'Password strength'}
            </span>
            <span className={`font-semibold ${textClass}`}>{label}</span>
          </div>
        </div>
      )}

      <div className={compact ? 'flex flex-wrap gap-x-2.5 gap-y-0.5 text-[10.5px]' : 'flex flex-wrap gap-x-3 gap-y-1 text-[11px]'}>
        {items.map((item) => {
          const dotColor = item.met
            ? 'bg-emerald-400'
            : password.length > 0 && !item.optional
            ? 'bg-red-400/80'
            : 'bg-zinc-600';
          const textColor = item.met
            ? 'text-emerald-300'
            : item.optional
            ? 'text-zinc-500'
            : password.length > 0
            ? 'text-zinc-300'
            : 'text-zinc-500';

          return (
            <span key={item.key} className={`inline-flex items-center gap-1.5 ${textColor}`}>
              <span className={`w-1.5 h-1.5 rounded-full shrink-0 ${dotColor}`} />
              <span>{item.text}</span>
            </span>
          );
        })}
      </div>
    </div>
  );
};
