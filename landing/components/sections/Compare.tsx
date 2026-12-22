"use client";

import Image from "next/image";
import { Fragment, useState } from "react";
import { compare } from "@/lib/content";
import logo from "@/public/logo.png";

/** A phone compares with one other at a time. */
export function Compare() {
  const [other, setOther] = useState(1);
  const onPhone = (index: number) => (index === 0 || index === other ? "" : "max-md:hidden");

  return (
    <section id="compare" className="overflow-clip bg-paper py-20 lg:py-28">
      <div className="wrap">
        <h2 className="max-w-[18ch]">{compare.title}</h2>

        <div role="group" aria-label="Compare with" className="mt-6 grid grid-cols-2 gap-1 rounded-[8px] bg-ground p-1 md:hidden">
          {compare.columns.slice(1).map((column, index) => (
            <button key={column} type="button" aria-pressed={other === index + 1} onClick={() => setOther(index + 1)} className={`press h-11 rounded-[6px] text-[0.9375rem] font-semibold ${other === index + 1 ? "bg-action text-on-action" : "text-soft"}`}>
              {column}
            </button>
          ))}
        </div>

        <div className="relative mt-6 md:mt-12">
          <div aria-hidden className="absolute -bottom-4 -top-5 left-[23%] w-[27%] rounded-[10px] bg-ground max-md:hidden dark:bg-raised" />
          <table className="relative w-full table-fixed text-left text-[0.9375rem] max-md:block md:text-base">
            <colgroup className="max-md:hidden">
              <col className="w-[23%]" />
              <col className="w-[27%]" />
              <col className="w-[27%]" />
              <col className="w-[23%]" />
            </colgroup>
            <thead className="max-md:block">
              <tr className="align-bottom max-md:grid max-md:grid-cols-2 max-md:items-end">
                <td className="max-md:hidden" />
                {compare.columns.map((column, index) => (
                  <th key={column} scope="col" className={`pb-3 pr-3 pt-2 font-semibold md:px-5 md:pb-6 md:pt-2 md:text-lg ${index === 0 ? "" : "text-soft"} ${onPhone(index)}`}>
                    {index === 0 && <Image src={logo} alt="" width={40} height={40} className="mb-2.5 size-9 md:size-10" />}
                    {column}
                  </th>
                ))}
              </tr>
            </thead>
            <tbody className="max-md:block">
              {compare.groups.map((group) => (
                <Fragment key={group.name}>
                  <tr className="max-md:block">
                    <th scope="rowgroup" colSpan={4} className="pb-2 pt-6 max-md:block text-xl font-semibold tracking-[-0.02em] max-md:pt-8 md:pt-9">
                      {group.name}
                    </th>
                  </tr>
                  {group.rows.map(([name, ...values]) => (
                    <Fragment key={name}>
                      <tr className="block md:hidden">
                        <th scope="colgroup" colSpan={4} className="block pb-0.5 pt-3 text-[0.8125rem] font-normal text-soft">
                          {name}
                        </th>
                      </tr>
                      <tr className="row align-top max-md:grid max-md:grid-cols-2">
                        <th scope="row" className="py-3.5 pr-4 font-normal text-soft max-md:hidden">
                          {name}
                        </th>
                        {values.map((value, index) => (
                          <td key={compare.columns[index]} className={`pb-3 pr-3 md:px-5 md:py-3.5 ${index === 0 ? "font-semibold" : "text-soft"} ${onPhone(index)}`}>
                            {value}
                          </td>
                        ))}
                      </tr>
                    </Fragment>
                  ))}
                </Fragment>
              ))}
            </tbody>
          </table>
        </div>
        <p className="mt-10 max-w-[62ch] text-soft">{compare.note}</p>
      </div>
    </section>
  );
}
